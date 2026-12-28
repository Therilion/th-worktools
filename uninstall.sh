#!/usr/bin/env bash
set -euo pipefail
# an exported CDPATH makes cd print the directory and breaks $(cd … && pwd)
unset CDPATH

src="${BASH_SOURCE[0]}"
case "$src" in */*) ;; *) src="./$src" ;; esac
while [ -L "$src" ]; do
  dir="$(cd -P "${src%/*}" && pwd)"
  src="$(readlink "$src")"
  case "$src" in /*) ;; *) src="$dir/$src" ;; esac
done
SELF_DIR="$(cd -P "${src%/*}" && pwd)"
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$SELF_DIR/lib.sh"

usage() {
  cat <<'USAGE'
Usage: uninstall.sh [--yes]
       uninstall.sh -h | --help

Remove the symlinks created by install.sh: kit links under the supported agents' skills directories (~/.claude/skills, ~/.gemini/config/skills), kit links under ~/.local/bin, and the fixed kit path ~/.local/share/th-worktools if it is a symlink. Dry-run unless --yes.

--yes  Apply the plan.

Paths that are not part of the kit, the clone, config, worktrees and agent settings are never touched.
USAGE
}

err() { echo "uninstall.sh: $*" >&2; }
bad_usage() { err "$1"; usage >&2; exit 2; }

YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --yes) YES=1 ;;
    *) bad_usage "unknown option: $1" ;;
  esac
  shift
done

CLONE_TARGET=""
if [ -L "$KIT_PATH" ]; then
  CLONE_TARGET="$(readlink "$KIT_PATH")"
  CLONE_TARGET="${CLONE_TARGET%/}"
fi

# shortcut: links through the fixed kit path match even if HOME was written differently, and direct clone links match literally; relative links and manual aliases are not guaranteed.
is_kit_link() {
  local dest="$1" target
  [ -L "$dest" ] || return 1
  target="$(readlink "$dest")"
  case "$target" in
    *"${KIT_PATH#"$HOME"}"/skills/th-*) return 0 ;;
  esac
  [ -n "$CLONE_TARGET" ] || return 1
  case "$target" in
    "$CLONE_TARGET"/skills/th-*) return 0 ;;
  esac
  return 1
}

TO_REMOVE=()
for a in $SUPPORTED; do
  dir="$(agent_dir "$a")"
  [ -d "$dir" ] || continue
  for entry in "$dir"/*; do
    if is_kit_link "$entry"; then
      TO_REMOVE+=("$entry")
    fi
  done
done

if [ -d "$BIN_DIR" ]; then
  for entry in "$BIN_DIR"/*; do
    if is_kit_link "$entry"; then
      TO_REMOVE+=("$entry")
    fi
  done
fi

KIT_IS_LINK=0
if [ -L "$KIT_PATH" ]; then
  KIT_IS_LINK=1
  TO_REMOVE+=("$KIT_PATH")
fi

if [ "${#TO_REMOVE[@]}" -eq 0 ]; then
  err "nothing to remove"
  exit 0
fi

KIT_DIR_EXISTS=0
if [ -d "$KIT_PATH" ]; then
  KIT_DIR_EXISTS=1
fi

for path in "${TO_REMOVE[@]}"; do
  printf '%-6s %s\n' remove "$path" >&2
  if [ "$YES" = 1 ]; then
    rm -f "$path"
  fi
done

err "left untouched:"
if [ "$KIT_IS_LINK" = 1 ]; then
  if [ "$KIT_DIR_EXISTS" = 1 ]; then
    err "  clone: $CLONE_TARGET"
  else
    err "  clone: $CLONE_TARGET (no longer there)"
  fi
elif [ "$KIT_DIR_EXISTS" = 1 ]; then
  err "  clone: $KIT_PATH"
fi
err "  config: ${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools"
err "  worktrees: ${TH_WORKTREES_ROOT:-$HOME/.worktrees} (config may set another root)"
err "  suggested permissions (if added): $HOME/.claude/settings.json, $HOME/.gemini/antigravity-cli/settings.json"
if [ "$YES" = 0 ]; then
  err "see the \"Desinstalar\" section in README.md (close worktrees with th-wt close before uninstalling)"
  err "dry run, nothing changed; run with --yes to apply"
else
  err "see the \"Desinstalar\" section in README.md"
  err "done"
fi
