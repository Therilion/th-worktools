#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

printf '%s\n' .env .wiki docs/local > "$TMP/repo/.gitignore"
git -C "$TMP/repo" add .gitignore
git -C "$TMP/repo" commit -q -m "gitignore"
git -C "$TMP/repo" push -q origin main
echo "SECRETO=1" > "$TMP/repo/.env"
mkdir -p "$TMP/repo/docs"

CONF_DIR="$TMP/xdg/th-worktools/repos/acme"
CONF="$CONF_DIR/demo.conf"
mkdir -p "$CONF_DIR"
export XDG_CONFIG_HOME="$TMP/xdg"

msg_tail="a linked directory must be inside the main checkout or strictly inside \$HOME, and must not contain the repo or overlap the worktrees root"

set_wiki_link() {
  local target="$1" repo_dir="${2:-$TMP/repo}"
  if [ -L "$repo_dir/.wiki" ]; then
    rm -f "$repo_dir/.wiki"
  else
    rm -rf "$repo_dir/.wiki"
  fi
  ln -s "$target" "$repo_dir/.wiki"
}

assert_rejected() {
  local name="$1" line="$2" want="$3" rc="$4" err="$5" out="$6"
  [ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$(cat "$err")]"
  grep -qF "th-wt: $CONF:$line:" "$err" || fail "$name: stderr sin '$CONF:$line:': [$(cat "$err")]"
  grep -qF "$want" "$err" || fail "$name: stderr sin '$want': [$(cat "$err")]"
  [ ! -s "$out" ] || fail "$name: stdout no vacío: [$(cat "$out")]"
}

assert_rejected_new() {
  local name="$1" branch="$2" line="$3" want="$4" rc="$5" repo_dir="${6:-$TMP/repo}" wt_root="${7:-$HOME/.worktrees}"
  assert_rejected "$name" "$line" "$want" "$rc" "$TMP/rej.err" "$TMP/rej.out"
  ! grep -qF "th-wt: fetching" "$TMP/rej.err" || fail "$name: stderr hizo fetch: [$(cat "$TMP/rej.err")]"
  [ ! -e "$wt_root/acme/demo/${branch//\//-}" ] || fail "$name: quedó el worktree de $branch"
  ! git -C "$repo_dir" show-ref --verify --quiet "refs/heads/$branch" || fail "$name: quedó la rama $branch"
  [ "$(git -C "$repo_dir" worktree list | grep -c "${branch//\//-}")" = 0 ] || fail "$name: git aún registra el worktree de $branch"
}

reject_new_origin() {
  local name="$1" branch="$2" line="$3" want="$4" repo_dir="${5:-$TMP/repo}" wt_root="${6:-$HOME/.worktrees}" rc=0
  (cd "$repo_dir" && "$WT" new "$branch" 2>"$TMP/rej.err" >"$TMP/rej.out") || rc=$?
  assert_rejected_new "$name" "$branch" "$line" "$want" "$rc" "$repo_dir" "$wt_root"
}

name="new con .wiki del checkout principal symlink a \$HOME sale con 4 antes del fetch, sin worktree ni rama"
set_wiki_link "$HOME"
printf 'link .wiki\n' > "$CONF"
reject_new_origin "$name" feature/lo-home 1 "resolves to $HOME: $msg_tail"
pass "$name"

name="new con .wiki symlink a / o a un directorio fuera de \$HOME sale con 4 antes del fetch, sin worktree ni rama"
set_wiki_link "/"
printf 'link .wiki\n' > "$CONF"
reject_new_origin "$name (/)" feature/lo-root 1 "resolves to /: $msg_tail"
mkdir -p "$TMP/fuera"
set_wiki_link "$TMP/fuera"
reject_new_origin "$name (fuera)" feature/lo-fuera 1 "resolves to $TMP/fuera: $msg_tail"
pass "$name"

name="new con .wiki symlink al propio checkout principal dentro de \$HOME sale con 4 y 'resolves to'"
set_wiki_link "$TMP/repo"
printf 'link .wiki\n' > "$CONF"
rc=0
(cd "$TMP/repo" && HOME="$TMP" GIT_CONFIG_GLOBAL="$TMP/home/.gitconfig" TH_WORKTREES_ROOT="$TMP/home/.worktrees" "$WT" new feature/lo-self 2>"$TMP/rej.err" >"$TMP/rej.out") || rc=$?
assert_rejected_new "$name" feature/lo-self 1 "resolves to $TMP/repo: $msg_tail" "$rc"
pass "$name"

name="new con .wiki symlink roto sale con 4 y 'is a broken symlink or cannot be resolved'"
set_wiki_link "$TMP/no-existe"
printf 'link .wiki\n' > "$CONF"
reject_new_origin "$name" feature/lo-broken 1 "is a broken symlink or cannot be resolved"
pass "$name"

name="checkout de una rama local existente con origen inválido sale con 4, sin worktree y conserva la rama"
git -C "$TMP/repo" branch feature/lo-co
before="$(git -C "$TMP/repo" rev-parse feature/lo-co)"
set_wiki_link "$HOME"
printf 'link .wiki\n' > "$CONF"
rc=0
(cd "$TMP/repo" && "$WT" checkout feature/lo-co 2>"$TMP/co.err" >"$TMP/co.out") || rc=$?
assert_rejected "$name" 1 "resolves to $HOME: $msg_tail" "$rc" "$TMP/co.err" "$TMP/co.out"
[ ! -e "$HOME/.worktrees/acme/demo/feature-lo-co" ] || fail "$name: quedó el worktree"
[ "$(git -C "$TMP/repo" worktree list | grep -c feature-lo-co)" = 0 ] || fail "$name: git aún registra el worktree"
[ "$(git -C "$TMP/repo" rev-parse -q --verify feature/lo-co)" = "$before" ] || fail "$name: la rama local cambió o desapareció"
pass "$name"

name="link <rama> cuando .wiki pasa a symlink a \$HOME sale con 4 (con enlace ya presente o con otra entrada pendiente) y no enlaza nada nuevo"
rm -f "$TMP/repo/.wiki"
mkdir -p "$TMP/repo/.wiki"
echo nota > "$TMP/repo/.wiki/nota.md"
printf 'link .wiki\n' > "$CONF"
(cd "$TMP/repo" && "$WT" new feature/lo-link >/dev/null 2>&1) || fail "$name: setup th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-lo-link"
[ -L "$dest/.wiki" ] || fail "$name: setup no enlazó .wiki"
set_wiki_link "$HOME"
rc=0
(cd "$TMP/repo" && "$WT" link feature/lo-link --json 2>"$TMP/lk1.err" >"$TMP/lk1.out") || rc=$?
assert_rejected "$name (a)" 1 "resolves to $HOME: $msg_tail" "$rc" "$TMP/lk1.err" "$TMP/lk1.out"
[ -L "$dest/.wiki" ] || fail "$name (a): borró el enlace existente"
printf 'link .env\nlink .wiki\n' > "$CONF"
rc=0
(cd "$TMP/repo" && "$WT" link feature/lo-link --json 2>"$TMP/lk2.err" >"$TMP/lk2.out") || rc=$?
assert_rejected "$name (b)" 2 "resolves to $HOME: $msg_tail" "$rc" "$TMP/lk2.err" "$TMP/lk2.out"
{ [ ! -e "$dest/.env" ] && [ ! -L "$dest/.env" ]; } || fail "$name (b): enlazó .env pese al origen inválido"
pass "$name"

name="new con link? .wiki de origen inválido sale con 4 (no se omite)"
set_wiki_link "$HOME"
printf 'link? .wiki\n' > "$CONF"
reject_new_origin "$name (symlink a \$HOME)" feature/lo-opt 1 "resolves to $HOME: $msg_tail"
set_wiki_link "$TMP/no-existe"
reject_new_origin "$name (roto)" feature/lo-opt-broken 1 "is a broken symlink or cannot be resolved"
pass "$name"

name="close (dry-run y --yes) con origen inválido en el .conf sale con 4 y conserva el worktree en disco"
printf 'link .env\n' > "$CONF"
(cd "$TMP/repo" && "$WT" new feature/lo-close >/dev/null 2>&1) || fail "$name: setup th-wt new falló"
close_dest="$HOME/.worktrees/acme/demo/feature-lo-close"
set_wiki_link "$HOME"
printf 'link .wiki\n' > "$CONF"
rc=0
(cd "$TMP/repo" && "$WT" close feature/lo-close 2>"$TMP/cl1.err" >"$TMP/cl1.out") || rc=$?
assert_rejected "$name (dry-run)" 1 "resolves to $HOME: $msg_tail" "$rc" "$TMP/cl1.err" "$TMP/cl1.out"
[ -d "$close_dest" ] || fail "$name (dry-run): borró el worktree"
rc=0
(cd "$TMP/repo" && "$WT" close feature/lo-close --yes 2>"$TMP/cl2.err" >"$TMP/cl2.out") || rc=$?
assert_rejected "$name (--yes)" 1 "resolves to $HOME: $msg_tail" "$rc" "$TMP/cl2.err" "$TMP/cl2.out"
[ -d "$close_dest" ] || fail "$name (--yes): borró el worktree"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/lo-close || fail "$name: borró la rama"
pass "$name"

name="permitidos (exit 0 y enlace creado): directorio real del checkout principal fuera de \$HOME, symlink a subdirectorio de \$HOME y symlink a archivo fuera de \$HOME"
rm -f "$TMP/repo/.wiki"
mkdir -p "$TMP/repo/.wiki"
echo nota > "$TMP/repo/.wiki/nota.md"
mkdir -p "$HOME/notas"
echo nota > "$HOME/notas/a.md"
rm -rf "$TMP/repo/docs/local"
ln -s "$HOME/notas" "$TMP/repo/docs/local"
mkdir -p "$TMP/fuera"
echo "APP=1" > "$TMP/fuera/app.env"
rm -f "$TMP/repo/.env"
ln -s "$TMP/fuera/app.env" "$TMP/repo/.env"
printf 'link .wiki\nlink docs/local\nlink .env\n' > "$CONF"
rc=0
out="$(cd "$TMP/repo" && "$WT" new feature/lo-ok --json 2>"$TMP/ok.err")" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$(cat "$TMP/ok.err")]"
ok_dest="$HOME/.worktrees/acme/demo/feature-lo-ok"
for p in .wiki docs/local .env; do
  [ -L "$ok_dest/$p" ] || fail "$name: $p no es un symlink"
  [ "$(readlink "$ok_dest/$p")" = "$TMP/repo/$p" ] || fail "$name: $p apunta a [$(readlink "$ok_dest/$p")]"
done
[ "$(jq -c .linked <<<"$out")" = '[".wiki","docs/local",".env"]' ] || fail "$name: salida=[$out]"
pass "$name"

name="new con .wiki symlink a un ancestro estricto del repo dentro de \$HOME sale con 4 y 'resolves to'"
mkdir -p "$HOME/projects"
git clone -q "$REMOTE_URL" "$HOME/projects/demo"
set_wiki_link "$HOME/projects" "$HOME/projects/demo"
printf 'link .wiki\n' > "$CONF"
reject_new_origin "$name" feature/lo-anc 1 "resolves to $HOME/projects: $msg_tail" "$HOME/projects/demo"
pass "$name"

name="new con .wiki symlink al ancestro o al repo con otras mayúsculas sale con 4 en sistema de archivos insensible a mayúsculas"
case_insensitive=0
touch "$TMP/case-check"
[ ! -e "$TMP/CASE-CHECK" ] || case_insensitive=1
rm -f "$TMP/case-check"
if [ "$case_insensitive" = 0 ]; then
  pass "$name (omitido: sistema de archivos sensible a mayúsculas)"
else
  set_wiki_link "$HOME/Projects" "$HOME/projects/demo"
  printf 'link .wiki\n' > "$CONF"
  reject_new_origin "$name (ancestro)" feature/lo-case-anc 1 "resolves to $HOME/Projects: $msg_tail" "$HOME/projects/demo"
  set_wiki_link "../DEMO" "$HOME/projects/demo"
  reject_new_origin "$name (repo)" feature/lo-case-self 1 "resolves to $HOME/projects/DEMO: $msg_tail" "$HOME/projects/demo"
  pass "$name"
fi

name="new con .wiki symlink a un ancestro en NFD cuando el directorio real está en NFC sale con 4 si el sistema de archivos unifica NFC/NFD"
nfc_seg="$(printf 'c\xc3\xb3digo')"
nfd_seg="$(printf 'co\xcc\x81digo')"
unicode_folded=0
touch "$TMP/$nfc_seg"
[ ! -e "$TMP/$nfd_seg" ] || unicode_folded=1
rm -f "$TMP/$nfc_seg"
if [ "$unicode_folded" = 0 ]; then
  pass "$name (omitido: el sistema de archivos distingue NFC y NFD)"
else
  mkdir -p "$HOME/$nfc_seg"
  git clone -q "$REMOTE_URL" "$HOME/$nfc_seg/demo"
  set_wiki_link "$HOME/$nfd_seg" "$HOME/$nfc_seg/demo"
  printf 'link .wiki\n' > "$CONF"
  reject_new_origin "$name" feature/lo-nfd-anc 1 "resolves to $HOME/$nfd_seg: $msg_tail" "$HOME/$nfc_seg/demo"
  pass "$name"
fi

name="permitido (exit 0 y enlace creado): subdirectorio del propio repo fuera de \$HOME escrito con otras mayúsculas en sistema insensible"
if [ "$case_insensitive" = 0 ]; then
  pass "$name (omitido: sistema de archivos sensible a mayúsculas)"
else
  set_wiki_link "../REPO/docs"
  printf 'link .wiki\n' > "$CONF"
  rc=0
  out="$(cd "$TMP/repo" && "$WT" new feature/lo-case-sub --json 2>"$TMP/sub.err")" || rc=$?
  [ "$rc" = 0 ] || fail "$name: exit=$rc: [$(cat "$TMP/sub.err")]"
  sub_dest="$HOME/.worktrees/acme/demo/feature-lo-case-sub"
  [ -L "$sub_dest/.wiki" ] || fail "$name: .wiki no es un symlink"
  [ "$(readlink "$sub_dest/.wiki")" = "$TMP/repo/.wiki" ] || fail "$name: .wiki apunta a [$(readlink "$sub_dest/.wiki")]"
  [ "$(jq -c .linked <<<"$out")" = '[".wiki"]' ] || fail "$name: salida=[$out]"
  pass "$name"
fi

name="new con .wiki symlink a la raíz de worktrees, a un worktree hermano o a un ancestro de esa raíz dentro de \$HOME, distinto de \$HOME, sale con 4"
printf 'link .env\n' > "$CONF"
(cd "$TMP/repo" && "$WT" new feature/lo-sib >/dev/null 2>&1) || fail "$name: setup th-wt new falló"
sib_dest="$HOME/.worktrees/acme/demo/feature-lo-sib"
set_wiki_link "$HOME/.worktrees"
printf 'link .wiki\n' > "$CONF"
reject_new_origin "$name (raíz)" feature/lo-wt-root 1 "resolves to $HOME/.worktrees: $msg_tail"
set_wiki_link "$sib_dest"
reject_new_origin "$name (hermano)" feature/lo-wt-sib 1 "resolves to $sib_dest: $msg_tail"
mkdir -p "$HOME/a/b"
set_wiki_link "$HOME/a"
rc=0
(cd "$TMP/repo" && TH_WORKTREES_ROOT="$HOME/a/b" "$WT" new feature/lo-wt-anc 2>"$TMP/rej.err" >"$TMP/rej.out") || rc=$?
assert_rejected_new "$name (ancestro de raíz)" feature/lo-wt-anc 1 "resolves to $HOME/a: $msg_tail" "$rc" "$TMP/repo" "$HOME/a/b"
pass "$name"
