#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# La rama por defecto local sale de refs/remotes/origin/HEAD; no se consulta la red.
git -C "$TMP/repo" remote set-head origin main >/dev/null

name="close sin --yes muestra ruta, rama, mergeada, cambios, commits sin push y qué se borra, y no toca nada"
(cd "$TMP/repo" && "$WT" new feature/x) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-x"
out="$(cd "$TMP/repo" && "$WT" close feature/x 2>&1)" || fail "$name: th-wt close falló: [$out]"
for pat in "branch: +feature/x" "merged: +true" "dirty: +false" "unpushed: +0 commits" "delete: +worktree and branch"; do
  printf '%s\n' "$out" | grep -qE "$pat" || fail "$name: falta [$pat]: [$out]"
done
printf '%s\n' "$out" | grep -qF "$dest" || fail "$name: falta la ruta: [$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio en el dry-run"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/x || fail "$name: se borró la rama en el dry-run"
pass "$name"

name="close --json sin --yes devuelve un único objeto con el plan"
out="$(cd "$TMP/repo" && "$WT" close feature/x --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
expected="{\"branch\":\"feature/x\",\"delete\":{\"branch\":true,\"worktree\":true},\"dirty\":false,\"ignored\":[],\"locked\":false,\"merged\":true,\"missing\":false,\"path\":\"$dest\",\"unpushed\":0}"
[ "$(printf '%s' "$out" | jq -S -c .)" = "$expected" ] || fail "$name: plan=[$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio en el dry-run"
pass "$name"

name="close de una rama sin worktree bajo la raíz → exit 4 sin borrar nada"
git -C "$TMP/repo" branch -q sin-worktree
rc=0
out="$(cd "$TMP/repo" && "$WT" close sin-worktree 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: rama sin worktree: exit=$rc, esperado 4: [$out]"
git -C "$TMP/repo" worktree add -q -b fuera "$TMP/fuera"
rc=0
out="$(cd "$TMP/repo" && "$WT" close fuera 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: worktree fuera de la raíz: exit=$rc, esperado 4: [$out]"
[ -d "$TMP/fuera" ] || fail "$name: se borró el worktree fuera de la raíz"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/sin-worktree || fail "$name: se borró la rama"
pass "$name"

name="close sin rama o con opción desconocida → exit 2 sin borrar nada"
rc=0
(cd "$TMP/repo" && "$WT" close >/dev/null 2>&1) || rc=$?
[ "$rc" = 2 ] || fail "$name: sin rama: exit=$rc, esperado 2"
rc=0
(cd "$TMP/repo" && "$WT" close feature/x --bogus >/dev/null 2>&1) || rc=$?
[ "$rc" = 2 ] || fail "$name: opción desconocida: exit=$rc, esperado 2"
[ -d "$dest" ] || fail "$name: se borró el worktree"
pass "$name"

name="close --yes de un worktree limpio con rama mergeada borra el directorio y la rama"
(cd "$TMP/repo" && "$WT" new feature/y) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-y"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/y --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/y && fail "$name: sigue la rama"
wts="$(git -C "$TMP/repo" worktree list --porcelain)"
case "$wts" in *"$dest"*) fail "$name: git worktree list aún muestra el worktree" ;; esac
pass "$name"

name="close --yes con rama no mergeada borra el directorio, conserva la rama y avisa"
(cd "$TMP/repo" && "$WT" new feature/z) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-z"
git -C "$dest" commit -q --allow-empty -m "trabajo sin mergear"
git -C "$dest" push -q origin HEAD:feature/z
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/z --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/z || fail "$name: se borró la rama no mergeada"
printf '%s\n' "$out" | grep -qE '^th-wt: .*feature/z.*kept' || fail "$name: no hay aviso de rama conservada: [$out]"
pass "$name"

name="close --yes borra una rama contenida en origin/main aunque main local esté atrasada"
(cd "$TMP/repo" && "$WT" new feature/w) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-w"
git -C "$dest" commit -q --allow-empty -m "integrado"
git -C "$dest" push -q origin HEAD:main
git -C "$TMP/repo" fetch -q origin
[ "$(git -C "$TMP/repo" rev-parse main)" != "$(git -C "$TMP/repo" rev-parse origin/main)" ] || fail "$name: el setup no dejó main atrasada"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/w --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/w && fail "$name: sigue la rama contenida en origin/main"
pass "$name"

name="close --yes con cambios sin commitear → exit 4, no borra nada y dice por qué"
(cd "$TMP/repo" && "$WT" new feature/d) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-d"
echo sucio > "$dest/sucio.txt"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/d --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/d || fail "$name: se borró la rama"
reason="$(printf '%s\n' "$out" | grep '^th-wt: ' || true)"
case "$reason" in *"uncommitted changes"*) ;; *) fail "$name: el motivo no dice cambios sin commitear: [$reason]" ;; esac
case "$reason" in *unpushed*) fail "$name: el motivo menciona commits sin push: [$reason]" ;; esac
pass "$name"

name="close --yes con commits sin push → exit 4, no borra nada y dice por qué"
(cd "$TMP/repo" && "$WT" new feature/p) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-p"
git -C "$dest" commit -q --allow-empty -m "sin push"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/p --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/p || fail "$name: se borró la rama"
reason="$(printf '%s\n' "$out" | grep '^th-wt: ' || true)"
case "$reason" in *"1 unpushed"*) ;; *) fail "$name: el motivo no dice 1 unpushed: [$reason]" ;; esac
case "$reason" in *uncommitted*) fail "$name: el motivo menciona cambios sin commitear: [$reason]" ;; esac
pass "$name"

name="close --yes --force con cambios y commits sin push cierra el worktree y conserva la rama no mergeada"
(cd "$TMP/repo" && "$WT" new feature/f) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-f"
git -C "$dest" commit -q --allow-empty -m "sin push"
echo sucio > "$dest/sucio.txt"
oid="$(git -C "$TMP/repo" rev-parse refs/heads/feature/f)"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/f --yes --force 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
[ "$(git -C "$TMP/repo" rev-parse refs/heads/feature/f)" = "$oid" ] || fail "$name: la rama cambió o no existe"
printf '%s\n' "$out" | grep -qE '^th-wt: .*feature/f.*kept' || fail "$name: no hay aviso de rama conservada: [$out]"
pass "$name"

name="close --yes desde dentro del worktree a cerrar → exit 4"
(cd "$TMP/repo" && "$WT" new feature/c) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-c"
mkdir "$dest/sub"
rc=0
out="$(cd "$dest/sub" && "$WT" close feature/c --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: desde un subdirectorio: exit=$rc, esperado 4: [$out]"
rc=0
out="$(cd "$dest" && "$WT" close feature/c --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: desde la raíz del worktree: exit=$rc, esperado 4: [$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/c || fail "$name: se borró la rama"
pass "$name"

name="close --yes --force desde dentro del worktree con otras mayúsculas en la ruta → exit 4"
case_insensitive=0
touch "$TMP/case-check"
[ ! -e "$TMP/CASE-CHECK" ] || case_insensitive=1
rm -f "$TMP/case-check"
if [ "$case_insensitive" = 0 ]; then
  pass "$name (omitido: sistema de archivos sensible a mayúsculas)"
else
  (cd "$TMP/repo" && "$WT" new feature/cc) || fail "$name: th-wt new falló"
  dest="$HOME/.worktrees/acme/demo/feature-cc"
  dest_upper="$HOME/.worktrees/acme/demo/FEATURE-CC"
  mkdir "$dest/sub"
  echo sucio > "$dest/sucio.txt"
  for label_cmd in "raíz (rama):$dest_upper:feature/cc" "subdirectorio (rama):$dest_upper/sub:feature/cc" "raíz (ruta):$dest_upper:$dest"; do
    label="${label_cmd%%:*}"
    rest="${label_cmd#*:}"
    cwd="${rest%%:*}"
    target="${rest#*:}"
    rc=0
    out="$(cd "$cwd" && "$WT" close "$target" --yes --force 2>&1)" || rc=$?
    [ "$rc" = 4 ] || fail "$name: $label: exit=$rc, esperado 4: [$out]"
    case "$out" in *"from inside it"*) ;; *) fail "$name: $label: el mensaje no dice 'from inside it': [$out]" ;; esac
    [ -d "$dest" ] || fail "$name: $label: se borró el directorio"
    [ -f "$dest/sucio.txt" ] || fail "$name: $label: se borró el archivo sin commit"
    wts="$(git -C "$TMP/repo" worktree list --porcelain)"
    case "$wts" in *"$dest"*) ;; *) fail "$name: $label: git worktree list ya no muestra el worktree" ;; esac
    git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/cc || fail "$name: $label: se borró la rama"
  done
  pass "$name"
fi

name="close de un worktree con el directorio borrado lo muestra como faltante y lo cierra sin --force"
(cd "$TMP/repo" && "$WT" new feature/m) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-m"
rm -rf "$dest"
out="$(cd "$TMP/repo" && "$WT" close feature/m --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.missing, .dirty, .merged]')" = "[true,null,true]" ] || fail "$name: plan=[$out]"
out="$(cd "$TMP/repo" && "$WT" close feature/m 2>&1)" || fail "$name: th-wt close falló: [$out]"
printf '%s\n' "$out" | grep -qi 'missing' || fail "$name: el plan no dice que falta el directorio: [$out]"
printf '%s\n' "$out" | grep -qE 'dirty: +unknown' || fail "$name: dirty no sale unknown: [$out]"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/m --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
wts="$(git -C "$TMP/repo" worktree list --porcelain)"
case "$wts" in *"$dest"*) fail "$name: git worktree list aún muestra el worktree" ;; esac
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/m && fail "$name: sigue la rama"
pass "$name"

name="close sin origin/HEAD local muestra merged desconocido, conserva la rama y sugiere git remote set-head origin -a"
(cd "$TMP/repo" && "$WT" new feature/u) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-u"
git -C "$TMP/repo" remote set-head origin -d >/dev/null
out="$(cd "$TMP/repo" && "$WT" close feature/u --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.merged, .delete.branch]')" = "[null,false]" ] || fail "$name: plan=[$out]"
out="$(cd "$TMP/repo" && "$WT" close feature/u 2>&1)" || fail "$name: th-wt close falló: [$out]"
printf '%s\n' "$out" | grep -qE 'merged: +unknown' || fail "$name: merged no sale unknown: [$out]"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/u --yes 2>&1)" || rc=$?
git -C "$TMP/repo" remote set-head origin main >/dev/null
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/u || fail "$name: se borró la rama con merged desconocido"
printf '%s\n' "$out" | grep -qF 'git remote set-head origin -a' || fail "$name: falta la sugerencia: [$out]"
pass "$name"

name="close --yes de un worktree bloqueado → exit 4 con mensaje"
(cd "$TMP/repo" && "$WT" new feature/l) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-l"
git -C "$TMP/repo" worktree lock "$dest"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/l --yes 2>&1)" || rc=$?
git -C "$TMP/repo" worktree unlock "$dest"
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
printf '%s\n' "$out" | grep -q '^th-wt: ' || fail "$name: falta el mensaje th-wt: [$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/l || fail "$name: se borró la rama"
pass "$name"

name="close --yes no borra del registro otros worktrees con el directorio faltante"
(cd "$TMP/repo" && "$WT" new feature/gone) || fail "$name: th-wt new falló"
gone="$HOME/.worktrees/acme/demo/feature-gone"
rm -rf "$gone"
(cd "$TMP/repo" && "$WT" new feature/g) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-g"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/g --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
wts="$(git -C "$TMP/repo" worktree list --porcelain)"
case "$wts" in *"$gone"*) ;; *) fail "$name: se borró del registro el worktree con directorio faltante" ;; esac
pass "$name"

name="close sin --yes lista los archivos ignorados que se van a borrar (solo nombres)"
common="$(git -C "$TMP/repo" rev-parse --git-common-dir)"
case "$common" in /*) ;; *) common="$TMP/repo/$common" ;; esac
printf '%s\n' .env build/ >> "$common/info/exclude"
(cd "$TMP/repo" && "$WT" new feature/i) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-i"
echo 'SECRET=no-imprimir' > "$dest/.env"
mkdir "$dest/build"
echo x > "$dest/build/x"
out="$(cd "$TMP/repo" && "$WT" close feature/i --json 2>&1)" || fail "$name: th-wt close --json falló: [$out]"
[ "$(printf '%s' "$out" | jq -c '[.ignored, .delete.worktree]')" = '[[".env","build/"],true]' ] || fail "$name: plan=[$out]"
case "$out" in *no-imprimir*) fail "$name: se imprimió el contenido de .env (json)" ;; esac
out="$(cd "$TMP/repo" && "$WT" close feature/i 2>&1)" || fail "$name: th-wt close falló: [$out]"
printf '%s\n' "$out" | grep -qE 'ignored: +\.env, build/' || fail "$name: el plan no lista los ignorados: [$out]"
case "$out" in *no-imprimir*) fail "$name: se imprimió el contenido de .env (texto)" ;; esac
[ -d "$dest" ] || fail "$name: se borró el directorio en el dry-run"
pass "$name"

name="close --yes nunca pierde un commit que llega mientras se cierra"
# git falso: reenvía al real y, una sola vez, hace un commit en el worktree justo antes de la llamada que coincide con FAKE_MATCH.
REAL_GIT="$(command -v git)"
mkdir "$TMP/fakebin"
cat > "$TMP/fakebin/git" <<'FAKE'
#!/bin/sh
if [ ! -e "$FAKE_MARK" ]; then
  case " $* " in
    $FAKE_MATCH) : > "$FAKE_MARK"; "$REAL_GIT" -C "$FAKE_DEST" commit -q --allow-empty -m carrera ;;
  esac
fi
exec "$REAL_GIT" "$@"
FAKE
chmod +x "$TMP/fakebin/git"
# (a) el commit llega antes de leer el oid de la rama
(cd "$TMP/repo" && "$WT" new feature/ra) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-ra"
base="$(git -C "$TMP/repo" rev-parse refs/heads/feature/ra)"
rc=0
out="$(cd "$TMP/repo" && REAL_GIT="$REAL_GIT" FAKE_DEST="$dest" FAKE_MARK="$TMP/mark-a" FAKE_MATCH='*rev-parse*refs/heads/feature/ra*' PATH="$TMP/fakebin:$PATH" "$WT" close feature/ra --yes 2>&1)" || rc=$?
[ -e "$TMP/mark-a" ] || fail "$name: (a) el git falso no inyectó el commit: [$out]"
[ "$(git -C "$TMP/repo" log -1 --format=%s refs/heads/feature/ra 2>/dev/null)" = carrera ] || fail "$name: (a) la rama no apunta al commit inyectado (rc=$rc): [$out]"
[ "$(git -C "$TMP/repo" rev-parse refs/heads/feature/ra^)" = "$base" ] || fail "$name: (a) la rama no es base + commit inyectado"
# (b) el commit llega justo antes de git worktree remove
(cd "$TMP/repo" && "$WT" new feature/rb) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-rb"
base="$(git -C "$TMP/repo" rev-parse refs/heads/feature/rb)"
rc=0
out="$(cd "$TMP/repo" && REAL_GIT="$REAL_GIT" FAKE_DEST="$dest" FAKE_MARK="$TMP/mark-b" FAKE_MATCH='*worktree remove*' PATH="$TMP/fakebin:$PATH" "$WT" close feature/rb --yes 2>&1)" || rc=$?
[ -e "$TMP/mark-b" ] || fail "$name: (b) el git falso no inyectó el commit: [$out]"
[ "$rc" = 0 ] || fail "$name: (b) exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: (b) sigue el directorio"
[ "$(git -C "$TMP/repo" log -1 --format=%s refs/heads/feature/rb 2>/dev/null)" = carrera ] || fail "$name: (b) la rama no apunta al commit inyectado: [$out]"
[ "$(git -C "$TMP/repo" rev-parse refs/heads/feature/rb^)" = "$base" ] || fail "$name: (b) la rama no es base + commit inyectado"
printf '%s\n' "$out" | grep -qE '^th-wt: .*feature/rb.*kept.*moved' || fail "$name: (b) falta el aviso de rama movida: [$out]"
line="$(printf '%s\n' "$out" | grep -E '^ +delete:' || true)"
case "$line" in *moved*) ;; *) fail "$name: (b) la línea delete: no dice moved: [$line]" ;; esac
case "$line" in *"not merged"*) fail "$name: (b) la línea delete: dice not merged: [$line]" ;; esac
# (c) igual que (b) con --yes --json: el objeto describe lo ejecutado
(cd "$TMP/repo" && "$WT" new feature/rc) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-rc"
rc=0
out="$(cd "$TMP/repo" && REAL_GIT="$REAL_GIT" FAKE_DEST="$dest" FAKE_MARK="$TMP/mark-c" FAKE_MATCH='*worktree remove*' PATH="$TMP/fakebin:$PATH" "$WT" close feature/rc --yes --json 2>"$TMP/err-c")" || rc=$?
[ -e "$TMP/mark-c" ] || fail "$name: (c) el git falso no inyectó el commit"
[ "$rc" = 0 ] || fail "$name: (c) exit=$rc, esperado 0: [$out]"
[ "$(printf '%s' "$out" | jq -c '.delete.branch')" = false ] || fail "$name: (c) delete.branch debería ser false: [$out]"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/rc || fail "$name: (c) se borró la rama"
pass "$name"

name="close --yes con el estado de git ilegible → exit 4, no borra nada y dice por qué"
(cd "$TMP/repo" && "$WT" new feature/bg) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-bg"
echo "gitdir: /nonexistent" > "$dest/.git"
out="$(cd "$TMP/repo" && GIT_CEILING_DIRECTORIES="$TMP" "$WT" close feature/bg --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.dirty, .delete.worktree]')" = "[null,false]" ] || fail "$name: plan=[$out]"
rc=0
out="$(cd "$TMP/repo" && GIT_CEILING_DIRECTORIES="$TMP" "$WT" close feature/bg --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
[ -d "$dest" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/bg || fail "$name: se borró la rama"
reason="$(printf '%s\n' "$out" | grep '^th-wt: ' || true)"
case "$reason" in *"cannot read git status"*) ;; *) fail "$name: el motivo no dice cannot read git status: [$reason]" ;; esac
pass "$name"

name="close muestra sin codificar los nombres ignorados con tildes"
common="$(git -C "$TMP/repo" rev-parse --git-common-dir)"
case "$common" in /*) ;; *) common="$TMP/repo/$common" ;; esac
printf '%s\n' 'producción.env' >> "$common/info/exclude"
(cd "$TMP/repo" && "$WT" new feature/tl) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-tl"
echo x > "$dest/producción.env"
out="$(cd "$TMP/repo" && "$WT" close feature/tl --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '.ignored')" = '["producción.env"]' ] || fail "$name: ignored=[$(printf '%s' "$out" | jq -c '.ignored')]"
out="$(cd "$TMP/repo" && "$WT" close feature/tl 2>&1)" || fail "$name: th-wt close falló: [$out]"
printf '%s\n' "$out" | grep -qE 'ignored: +producción\.env' || fail "$name: el texto no muestra el nombre: [$out]"
pass "$name"

name="close con el estado de git ilegible muestra ignored desconocido"
(cd "$TMP/repo" && "$WT" new feature/ig) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-ig"
echo "gitdir: /nonexistent" > "$dest/.git"
out="$(cd "$TMP/repo" && GIT_CEILING_DIRECTORIES="$TMP" "$WT" close feature/ig --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '.ignored')" = null ] || fail "$name: ignored=[$(printf '%s' "$out" | jq -c '.ignored')], esperado null"
out="$(cd "$TMP/repo" && GIT_CEILING_DIRECTORIES="$TMP" "$WT" close feature/ig 2>&1)" || fail "$name: th-wt close falló: [$out]"
printf '%s\n' "$out" | grep -qE 'ignored: +unknown' || fail "$name: el plan no dice ignored unknown: [$out]"
(cd "$TMP/repo" && "$WT" new feature/igm) || fail "$name: th-wt new falló"
rm -rf "$HOME/.worktrees/acme/demo/feature-igm"
out="$(cd "$TMP/repo" && "$WT" close feature/igm --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '.ignored')" = '[]' ] || fail "$name: con el directorio faltante ignored=[$(printf '%s' "$out" | jq -c '.ignored')], esperado []"
pass "$name"

name="close sin --yes con el estado ilegible dice en el plan por qué se bloquea"
(cd "$TMP/repo" && "$WT" new feature/bp) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-bp"
echo "gitdir: /nonexistent" > "$dest/.git"
out="$(cd "$TMP/repo" && GIT_CEILING_DIRECTORIES="$TMP" "$WT" close feature/bp 2>&1)" || fail "$name: th-wt close falló: [$out]"
line="$(printf '%s\n' "$out" | grep -E '^ +delete:' || true)"
case "$line" in *"cannot read git status"*) ;; *) fail "$name: la línea delete: no da el motivo: [$line]" ;; esac
case "$line" in *uncommitted*) fail "$name: la línea delete: menciona cambios sin commitear: [$line]" ;; esac
pass "$name"

name="close --yes conserva la rama si sigue en uso en otro worktree"
(cd "$TMP/repo" && "$WT" new feature/sh) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-sh"
git -C "$TMP/repo" worktree add -q -f "$TMP/dup" feature/sh
out="$(cd "$TMP/repo" && "$WT" close feature/sh --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '.delete')" = '{"worktree":true,"branch":false}' ] || fail "$name: plan=[$out]"
out="$(cd "$TMP/repo" && "$WT" close feature/sh 2>&1)" || fail "$name: th-wt close falló: [$out]"
line="$(printf '%s\n' "$out" | grep -E '^ +delete:' || true)"
case "$line" in *"checked out in another worktree"*) ;; *) fail "$name: la línea delete: no da el motivo: [$line]" ;; esac
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/sh --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/sh || fail "$name: se borró la rama en uso"
printf '%s\n' "$out" | grep -qE '^th-wt: .*feature/sh.*checked out in another worktree' || fail "$name: falta el aviso: [$out]"
[ -d "$TMP/dup" ] || fail "$name: se tocó el otro worktree"
git -C "$TMP/repo" worktree remove --force "$TMP/dup"
pass "$name"

name="close muestra tal cual los nombres ignorados con espacios"
common="$(git -C "$TMP/repo" rev-parse --git-common-dir)"
case "$common" in /*) ;; *) common="$TMP/repo/$common" ;; esac
printf '%s\n' 'secret file.txt' >> "$common/info/exclude"
(cd "$TMP/repo" && "$WT" new feature/sp) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-sp"
echo x > "$dest/secret file.txt"
out="$(cd "$TMP/repo" && "$WT" close feature/sp --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '.ignored')" = '["secret file.txt"]' ] || fail "$name: ignored=[$(printf '%s' "$out" | jq -c '.ignored')]"
pass "$name"

name="close --yes al borrar la rama borra también su configuración branch.<rama>"
(cd "$TMP/repo" && "$WT" new feature/cfg) || fail "$name: th-wt new falló"
git -C "$TMP/repo" config branch.feature/cfg.remote origin
git -C "$TMP/repo" config branch.feature/cfg.merge refs/heads/feature/cfg
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/cfg --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/cfg && fail "$name: sigue la rama"
left="$(git -C "$TMP/repo" config --get-regexp '^branch\.feature/cfg\.' || true)"
[ -z "$left" ] || fail "$name: queda configuración: [$left]"
pass "$name"

name="close --yes sin poder borrar la rama da el error real, no 'moved'"
if [ "$(git -C "$TMP/repo" rev-parse --show-ref-format 2>/dev/null || echo files)" != files ]; then
  pass "$name (omitido: reftable)"
else
  (cd "$TMP/repo" && "$WT" new feature/lk) || fail "$name: th-wt new falló"
  dest="$HOME/.worktrees/acme/demo/feature-lk"
  common="$(git -C "$TMP/repo" rev-parse --git-common-dir)"
  case "$common" in /*) ;; *) common="$TMP/repo/$common" ;; esac
  lock="$common/refs/heads/feature/lk.lock"
  touch "$lock"
  rc=0
  out="$(cd "$TMP/repo" && "$WT" close feature/lk --yes 2>&1)" || rc=$?
  rm -f "$lock"
  [ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
  [ ! -e "$dest" ] || fail "$name: sigue el directorio"
  git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/lk || fail "$name: se borró la rama"
  warn="$(printf '%s\n' "$out" | grep -E '^th-wt: .*feature/lk.*kept' || true)"
  [ -n "$warn" ] || fail "$name: falta el aviso de rama conservada: [$out]"
  case "$warn" in *moved*) fail "$name: el aviso dice moved: [$warn]" ;; esac
  case "$warn" in *lock*) ;; *) fail "$name: el aviso no incluye el error de git: [$warn]" ;; esac
  pass "$name"
fi

name="close con un nombre de rama inválido → exit 2"
for bad in 'feat~1' 'a..b'; do
  rc=0
  out="$(cd "$TMP/repo" && "$WT" close "$bad" --json 2>/dev/null)" || rc=$?
  [ "$rc" = 2 ] || fail "$name: [$bad]: exit=$rc, esperado 2"
  [ -z "$out" ] || fail "$name: [$bad]: hay salida en stdout: [$out]"
done
pass "$name"

name="close --yes conserva la rama por defecto de origin aunque esté contenida, y borra solo el worktree"
git -C "$TMP/repo" remote set-head origin main >/dev/null
git -C "$TMP/repo" checkout -q -b side
(cd "$TMP/repo" && "$WT" checkout main) || fail "$name: th-wt checkout main falló"
dest="$HOME/.worktrees/acme/demo/main"
[ -d "$dest" ] || fail "$name: no existe $dest"
main_before="$(git -C "$TMP/repo" rev-parse refs/heads/main)"
merge_before="$(git -C "$TMP/repo" config --get branch.main.merge)"

rc=0
err="$(cd "$TMP/repo" && "$WT" close main 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: (dry run) exit=$rc, esperado 0: [$err]"
case "$err" in *"default branch"*) ;; *) fail "$name: (dry run) no dice que se conserva la rama por defecto: [$err]" ;; esac
[ -d "$dest" ] || fail "$name: (dry run) se borró el worktree"

rc=0
out="$(cd "$TMP/repo" && "$WT" close main --yes --json 2>"$TMP/err-main")" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$(cat "$TMP/err-main")]"
[ "$(printf '%s' "$out" | jq -c '[.merged, .delete.worktree, .delete.branch]')" = '[true,true,false]' ] || fail "$name: json=[$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
[ "$(git -C "$TMP/repo" rev-parse refs/heads/main)" = "$main_before" ] || fail "$name: cambió refs/heads/main"
[ "$(git -C "$TMP/repo" config --get branch.main.merge)" = "$merge_before" ] || fail "$name: se perdió branch.main.merge"
grep -q 'kept' "$TMP/err-main" || fail "$name: falta el aviso de rama conservada: [$(cat "$TMP/err-main")]"
git -C "$TMP/repo" checkout -q main
pass "$name"

name="close con un directorio sin seguimiento que solo contiene archivos ignorados marca dirty false e ignored con el directorio"
common="$(git -C "$TMP/repo" rev-parse --git-common-dir)"
case "$common" in /*) ;; *) common="$TMP/repo/$common" ;; esac
printf '%s\n' '*.ign' >> "$common/info/exclude"
(cd "$TMP/repo" && "$WT" new feature/ign-dir) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-ign-dir"
mkdir -p "$dest/only_ign_dir"
echo x > "$dest/only_ign_dir/a.ign"
out="$(cd "$TMP/repo" && "$WT" close feature/ign-dir --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.dirty, .ignored]')" = '[false,["only_ign_dir/"]]' ] || fail "$name: json=[$out]"
pass "$name"

name="close con un directorio sin seguimiento que mezcla archivos ignorados y sin ignorar marca dirty true e ignored con el archivo"
(cd "$TMP/repo" && "$WT" new feature/mixed-dir) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-mixed-dir"
mkdir -p "$dest/mixed_dir"
echo x > "$dest/mixed_dir/a.ign"
echo y > "$dest/mixed_dir/b.txt"
out="$(cd "$TMP/repo" && "$WT" close feature/mixed-dir --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.dirty, .ignored]')" = '[true,["mixed_dir/a.ign"]]' ] || fail "$name: json=[$out]"
pass "$name"
