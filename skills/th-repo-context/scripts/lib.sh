# shellcheck shell=bash

die() { echo "th-ctx: $2" >&2; exit "$1"; }
bad_usage() { [ $# -eq 0 ] || echo "th-ctx: $1" >&2; usage >&2; exit 2; }
# For an argument no option arm matched: -h/--help prints usage (exit 0), anything else is a usage error.
bad_arg() {
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -*) bad_usage "unknown option: $1" ;;
    *) bad_usage "unexpected argument: $1" ;;
  esac
}

# Reads the user's ctx.conf into $CTX_EXCLUDE: one find test per 'exclude' line (a name prunes that directory at any depth, a path prunes only ./<path>).
# Parsed line by line, never sourced; '#' and empty lines are ignored, CRLF is tolerated; a bad line exits 4. No file: nothing excluded.
read_ctx_conf() {
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/ctx.conf" line action p extra n=0
  CTX_EXCLUDE=()
  [ -e "$conf" ] || return 0
  { [ -f "$conf" ] && [ -r "$conf" ]; } || die 4 "cannot read $conf"
  # the last line may lack a newline
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    action="" p="" extra=""
    read -r action p extra <<<"$line"
    case "$action" in
      ""|"#"*) continue ;;
      exclude) ;;
      *) die 4 "$conf:$n: unknown action '$action' (only 'exclude' is supported)" ;;
    esac
    { [ -n "$p" ] && [ -z "$extra" ]; } || die 4 "$conf:$n: expected 'exclude <dir>'"
    # wrapping in slashes catches absolute paths, '.', '..', empty segments and a trailing slash in one pattern
    case "/$p/" in
      //*|*//*|*/./*|*/../*) die 4 "$conf:$n: exclude must be a directory name or a path relative to the repo root, without '.', '..' or empty segments and without a trailing slash: $p" ;;
    esac
    case "$p" in
      *[*?[]*) die 4 "$conf:$n: globs are not supported: $p" ;;
      */*) CTX_EXCLUDE+=( -o -path "./$p" ) ;;
      *) CTX_EXCLUDE+=( -o -name "$p" ) ;;
    esac
  done < "$conf"
}

# Sets $root to the top level of the current repo or worktree.
resolve_root() {
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || die 4 "not a git repository: $PWD"
  # a git hook or a bare-repo alias exports these; later git calls use -C <dir> and must find each directory's own repo
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
}

# Validates --path $1 against $root: relative, no '..' segment, an existing directory. Prints it normalized: no leading './', no '//' or '/./', no trailing '/' ('.' for the root).
check_path() {
  local p="$1" l
  case "$p" in
    /*) die 4 "--path must be relative to the repo root: $1" ;;
  esac
  p="$(normalize_path "$p")"
  case "/$p/" in
    */../*) die 4 "--path must not contain '..': $1" ;;
  esac
  l="$(path_symlinks "$p")"
  if [ -n "$l" ]; then
    if ! link_verdict "${l%%$'\n'*}"; then
      case "$link_why" in
        tracked) die 4 "--path goes through a symlink tracked by git: $p" ;;
        target) die 4 "--path goes through a symlink whose target is not allowed: $p" ;;
        unresolved) die 4 "--path goes through a symlink whose target cannot be resolved: $p" ;;
        *) die 4 "--path goes through a symlink that is not followed: $p" ;;
      esac
    fi
    case "$l" in *$'\n'*) die 4 "--path goes through a nested symlink: $p" ;; esac
  fi
  [ -d "$root/$p" ] || die 4 "--path is not a directory in the repo: $1"
  printf '%s\n' "$p"
}

normalize_path() {
  local p="$1"
  while :; do
    case "$p" in
      ./*) p="${p#./}" ;;
      *//*) p="${p%%//*}/${p#*//}" ;;
      */./*) p="${p%%/./*}/${p#*/./}" ;;
      */.) p="${p%/.}" ;;
      */) p="${p%/}" ;;
      *) break ;;
    esac
  done
  printf '%s\n' "${p:-.}"
}

# Prints every prefix of the relative path $1 that is a symlink in the work tree, one per line, outermost first.
path_symlinks() {
  local rest="$1" acc="" seg
  [ "$rest" != . ] || return 0
  while [ -n "$rest" ]; do
    seg="${rest%%/*}"
    if [ "$seg" = "$rest" ]; then rest=""; else rest="${rest#*/}"; fi
    acc="${acc:+$acc/}$seg"
    if [ -L "$root/$acc" ]; then printf '%s\n' "$acc"; fi
  done
}

# True when the relative path $1 is a symlink tracked by git (index mode 120000).
is_tracked_link() {
  local out
  out="$(git -C "$root" ls-files -s -- ":(literal)${1#./}" 2>/dev/null || true)"
  case "$out" in 120000\ *) return 0 ;; esac
  return 1
}

# Prints the canonical target of the symlink $1: a directory via cd -P, a file as its resolved directory plus its name. Fails if it is neither.
link_target() {
  local t="$1" n=0 d r
  if [ -d "$t" ]; then (cd -P "$t" 2>/dev/null && pwd); return; fi
  [ -f "$t" ] || return 1
  while [ -L "$t" ] && [ "$n" -lt 40 ]; do
    d="$(dirname "$t")"; r="$(readlink "$t")"
    case "$r" in /*) t="$r" ;; *) t="$d/$r" ;; esac
    n=$((n + 1))
  done
  d="$(cd -P "$(dirname "$t")" 2>/dev/null && pwd)" || return 1
  printf '%s/%s\n' "${d%/}" "${t##*/}"
}

# True when the canonical target $1 is strictly inside the canonical $HOME and is neither the repo root nor an ancestor of it. Needs $root.
target_allowed() {
  local h
  h="$(cd -P "${HOME:-/nonexistent}" 2>/dev/null && pwd)" || return 1
  [ -n "$h" ] && [ "$h" != / ] || return 1
  case "$1" in "$h"/?*) ;; *) return 1 ;; esac
  case "$root/" in "$1"/*) return 1 ;; esac
  return 0
}

# The one rule for following a symlink, used by the walk and by --path. $1 is the link's path relative to the repo root (it must exist as a directory or a file).
# Returns 0 if it may be followed. Otherwise returns 1 and sets $link_why: nested (its parent belongs to another git repo: a wiki clone, a submodule),
# tracked (committed in this repo), unresolved (broken, or its target cannot be entered), target (not under $HOME, or it contains the repo).
link_verdict() {
  local rel="${1#./}" top t
  link_why=""
  top="$(git -C "$(dirname "$root/$rel")" rev-parse --show-toplevel 2>/dev/null)" || top=""
  if [ "$top" != "$root" ]; then link_why=nested; return 1; fi
  if is_tracked_link "$rel"; then link_why=tracked; return 1; fi
  t="$(link_target "$root/$rel")" || { link_why=unresolved; return 1; }
  if ! target_allowed "$t"; then link_why=target; return 1; fi
  return 0
}
