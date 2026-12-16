# shellcheck shell=bash

die() { echo "th-ctx: $2" >&2; exit "$1"; }
# Prints only the subcommand's synopsis line from usage(); fields are compared, not regex-matched, and $cmd comes through ENVIRON (awk -v would expand backslash escapes), so 'i.dex' or 'index x' never match 'index'.
bad_usage() {
  [ $# -eq 0 ] || echo "th-ctx: $1" >&2
  usage | c="${cmd:-}" awk -v t="th-ctx" '
    BEGIN { c = ENVIRON["c"] }
    { sub(/^Usage: /, ""); sub(/^ +/, "") }
    $1 == t && $2 ~ /^\[/ && $3 == "-h" { subs = $2; next }
    !found && $1 == t && $2 == c { print "Usage: " $0 " (see " t " " c " --help)"; found = 1 }
    END { if (!found) { gsub(/[][]/, "", subs); print "Usage: " t " <" subs "> ... (see " t " --help)" } }' >&2
  exit 2
}
# For an argument no option arm matched: -h/--help prints usage (exit 0), anything else is a usage error.
bad_arg() {
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -*) bad_usage "unknown option: $1" ;;
    *) bad_usage "unexpected argument: $1" ;;
  esac
}

# Reads the user's ctx.conf into $CTX_EXCLUDE: one find test per 'exclude' line (a name prunes that directory at any depth, a path prunes only ./<path>),
# and into $CTX_DOCS: one "<line>\t<owner>/<repo>\t<dir>" entry per 'docs' line (resolve_docs keeps the ones for this repo).
# Parsed line by line, never sourced; '#' and empty lines are ignored, CRLF is tolerated; a bad line exits 4. No file: nothing excluded.
read_ctx_conf() {
  local line action p q extra n=0
  CTX_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/ctx.conf"
  CTX_EXCLUDE=() CTX_DOCS=()
  [ -e "$CTX_CONF" ] || return 0
  { [ -f "$CTX_CONF" ] && [ -r "$CTX_CONF" ]; } || die 4 "cannot read $CTX_CONF"
  # the last line may lack a newline
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    action="" p="" q="" extra=""
    read -r action p q extra <<<"$line"
    case "$action" in
      ""|"#"*) continue ;;
      exclude) ;;
      docs)
        { [ -n "$q" ] && [ -z "$extra" ] && repo_slug_ok "$p"; } || die 4 "$CTX_CONF:$n: expected 'docs <owner>/<repo> <dir>'"
        case "$q" in /*|\~/*) ;; *) die 4 "$CTX_CONF:$n: docs dir must be absolute or start with '~/': $q" ;; esac
        # one trailing slash is allowed; rows, groups and --path all use the dir as written, so it must already be normalized
        case "${q%/}/" in *//*|*/./*|*/../*) die 4 "$CTX_CONF:$n: docs dir must not contain '.', '..' or empty segments: $q" ;; esac
        CTX_DOCS+=( "$n"$'\t'"$p"$'\t'"$q" )
        continue ;;
      *) die 4 "$CTX_CONF:$n: unknown action '$action' (only 'exclude' and 'docs' are supported)" ;;
    esac
    { [ -n "$p" ] && [ -z "$q" ]; } || die 4 "$CTX_CONF:$n: expected 'exclude <dir>'"
    # wrapping in slashes catches absolute paths, '.', '..', empty segments and a trailing slash in one pattern
    case "/$p/" in
      //*|*//*|*/./*|*/../*) die 4 "$CTX_CONF:$n: exclude must be a directory name or a path relative to the repo root, without '.', '..' or empty segments and without a trailing slash: $p" ;;
    esac
    case "$p" in
      *[*?[]*) die 4 "$CTX_CONF:$n: globs are not supported: $p" ;;
      */*) CTX_EXCLUDE+=( -o -path "./$p" ) ;;
      *) CTX_EXCLUDE+=( -o -name "$p" ) ;;
    esac
  done < "$CTX_CONF"
}

# True when $1 is an <owner>/<repo> as th-wt accepts it from the origin URL: two or more segments, none empty, '.' or '..', no ':' or '@'.
repo_slug_ok() {
  case "/$1/" in
    *[:@]*|*//*|*/./*|*/../*) return 1 ;;
    /*/*/) return 0 ;;
  esac
  return 1
}

# Sets $DOCS_DIR (as written, '~/' expanded, no trailing '/') and $DOCS_CANON from the 'docs' lines for this repo's origin (same parsing as th-wt), in ctx.conf order.
# A missing dir warns and is skipped, a repeated canonical dir is dropped, one outside $HOME or containing the repo exits 4. No origin or an unsupported URL: none. Needs $root.
resolve_docs() {
  local url repo e n r raw d c i
  DOCS_DIR=() DOCS_CANON=()
  [ "${#CTX_DOCS[@]}" -gt 0 ] || return 0
  url="$(git -C "$root" config --get remote.origin.url)" || return 0
  repo="$(printf '%s' "$url" | sed -E 's#^(git@[^:]+:|https?://[^/]+/)##; s#\.git$##')"
  repo_slug_ok "$repo" || return 0
  for e in "${CTX_DOCS[@]}"; do
    IFS=$'\t' read -r n r raw <<<"$e"
    [ "$r" = "$repo" ] || continue
    case "$raw" in \~/*) d="${HOME%/}/${raw#\~/}" ;; *) d="$raw" ;; esac
    d="${d%/}"
    d="${d:-/}"
    if [ ! -d "$d" ] || ! c="$(cd -P "$d" 2>/dev/null && pwd)"; then
      echo "th-ctx: warning: docs dir not found: $raw" >&2
      continue
    fi
    if ! target_allowed "$c"; then
      [ "$target_why" != repo ] || die 4 "$CTX_CONF:$n: docs dir must not contain the repo: $raw"
      die 4 "$CTX_CONF:$n: docs dir must be inside \$HOME: $raw"
    fi
    i=0
    while [ "$i" -lt "${#DOCS_CANON[@]}" ] && [ "${DOCS_CANON[$i]}" != "$c" ]; do i=$((i + 1)); done
    [ "$i" = "${#DOCS_CANON[@]}" ] || continue
    DOCS_DIR+=( "$d" ) DOCS_CANON+=( "$c" )
  done
}

# Sets $root to the top level of the current repo or worktree.
resolve_root() {
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || die 4 "not a git repository: $PWD"
  # a git hook or a bare-repo alias exports these; later git calls use -C <dir> and must find each directory's own repo
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
}

# Validates the relative --path $1 against $root: no '..' segment, an existing directory. Prints it normalized: no leading './', no '//' or '/./', no trailing '/' ('.' for the root).
check_path() {
  local p l
  p="$(normalize_path "$1")"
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

# Validates the absolute --path $1: a directory that is, canonically, a declared docs dir of this repo or inside one. Sets $path (normalized),
# $abs_dir (that docs dir as declared), $abs_canon (its canonical path) and $abs_sub (./<subpath> under $abs_canon, '.' for itself).
check_abs_path() {
  local p c="" i=0 dc
  p="$(normalize_path "$1")"
  [ "$p" != . ] || p=/
  case "/$p/" in */../*) die 4 "--path must be relative to the repo root or inside a declared docs dir: $1" ;; esac
  if [ -d "$p" ]; then c="$(cd -P "$p" 2>/dev/null && pwd)" || c=""; fi
  while [ "$i" -lt "${#DOCS_DIR[@]}" ]; do
    dc="${DOCS_CANON[$i]}"
    if [ -n "$c" ]; then
      # shellcheck disable=SC2034 # read by ctx_index
      case "$c/" in "$dc"/*) path="$p" abs_dir="${DOCS_DIR[$i]}" abs_canon="$dc" abs_sub=".${c#"$dc"}"; return 0 ;; esac
    else
      # shortcut: what is not a directory cannot be resolved, so it is compared as written against the dir as declared and as canonical
      case "$p/" in "${DOCS_DIR[$i]}"/*|"$dc"/*) die 4 "--path is not a directory: $1" ;; esac
    fi
    i=$((i + 1))
  done
  die 4 "--path must be relative to the repo root or inside a declared docs dir: $1"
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
# On failure $target_why says which rule failed: home or repo.
target_allowed() {
  local h
  target_why=home
  h="$(cd -P "${HOME:-/nonexistent}" 2>/dev/null && pwd)" || return 1
  [ -n "$h" ] && [ "$h" != / ] || return 1
  case "$1" in "$h"/?*) ;; *) return 1 ;; esac
  target_why=repo
  case "$root/" in "$1"/*) return 1 ;; esac
  return 0
}

# The one rule for following a symlink, used by the walk and by --path. $1 is the link's path relative to the repo root (it must exist as a directory or a file).
# Returns 0 if it may be followed. Otherwise returns 1 and sets $link_why: nested (its parent belongs to another git repo: a wiki clone, a submodule),
# tracked (committed in this repo), unresolved (broken, or its target cannot be entered), target (not under $HOME, or it contains the repo). $link_dest is the canonical target.
link_verdict() {
  local rel="${1#./}" top t
  link_why="" link_dest=""
  top="$(git -C "$(dirname "$root/$rel")" rev-parse --show-toplevel 2>/dev/null)" || top=""
  if [ "$top" != "$root" ]; then link_why=nested; return 1; fi
  if is_tracked_link "$rel"; then link_why=tracked; return 1; fi
  t="$(link_target "$root/$rel")" || { link_why=unresolved; return 1; }
  # shellcheck disable=SC2034 # read by ctx_follow_link
  link_dest="$t"
  if ! target_allowed "$t"; then link_why=target; return 1; fi
  return 0
}

# True when $1 is a ref under refs/remotes/origin/.
is_origin_ref() {
  case "$1" in refs/remotes/origin/*) return 0 ;; esac
  return 1
}

# Sets $base (origin/<branch>) from branch $1, or from the local refs/remotes/origin/HEAD when empty. Offline: only local refs.
resolve_base() {
  local ref
  if [ -n "$1" ]; then
    ref="refs/remotes/origin/$1"
    git show-ref --verify -q "$ref" || die 4 "no local ref for base: origin/$1"
  else
    ref="$(git symbolic-ref -q refs/remotes/origin/HEAD)" || die 4 "no default branch for origin; pass --base"
    { is_origin_ref "$ref" && git show-ref --verify -q "$ref"; } || die 4 "no default branch for origin; pass --base"
  fi
  # shellcheck disable=SC2034 # read by ctx_index
  base="${ref#refs/remotes/}"
}

# Uncommitted and untracked files. Not 'git diff': it rewrites the index even with --no-optional-locks.
# Not changed files: untracked directories (a nested clone), untracked symlinks (a linked .wiki, even broken) and whatever is untracked under .codegraph/ (th-wt creates it).
# Their names would match unrelated docs. Submodules are ignored too.
uncommitted_files() {
  git --no-optional-locks status --porcelain -z --no-renames --untracked-files=all --ignore-submodules=all | tr '\0' '\n' | while IFS= read -r e; do
    case "$e" in "?? .codegraph/"*) continue ;; esac
    if [ "${e:0:2}" != "??" ] || { [ ! -d "${e:3}" ] && [ ! -L "${e:3}" ]; }; then printf '%s\n' "${e:3}"; fi
  done
}

# True when $1 matches the ticket key format ^[A-Z][A-Z0-9]+-[0-9]+$ under C locale.
valid_ticket_key() {
  local LC_ALL=C
  [[ "$1" =~ ^[A-Z][A-Z0-9]+-[0-9]+$ ]]
}

# Sets $ticket from explicit $1 or from the first [A-Z][A-Z0-9]+-[0-9]+ match in the current branch name (empty if detached HEAD or no match).
resolve_ticket() {
  local branch
  ticket=""
  if [ -n "$1" ]; then
    ticket="$1"
    return 0
  fi
  branch="$(git -C "$root" symbolic-ref --short -q HEAD 2>/dev/null || true)"
  if [ -n "$branch" ]; then
    local LC_ALL=C
    if [[ "$branch" =~ [A-Z][A-Z0-9]+-[0-9]+ ]]; then
      # shellcheck disable=SC2034 # read by ctx_index
      ticket="${BASH_REMATCH[0]}"
    fi
  fi
}

# Prints "<file>\t<pattern>" for every file changed against $1 (plan §7.1, §7.2): its path, and its name when no other tracked or changed file has it.
# Names with control characters are left out (they would break the rows). Run it from the repo root.
# shortcut: a name with a newline is split in two; read -z output directly if one ever shows up.
ctx_patterns() {
  local mb committed uncommitted tracked
  mb="$(git merge-base "refs/remotes/$1" HEAD 2>/dev/null)" || die 4 "no merge base between $1 and HEAD (unrelated histories or shallow clone?)"
  # raw output alternates ":<old mode> <new mode> ..." and path lines; gitlinks (160000, a submodule bump) are not files
  committed="$(git diff-tree -r --no-renames -z "$mb" HEAD | tr '\0' '\n' | awk 'NR % 2 { gitlink = ($1 == ":160000" || $2 == "160000"); next } !gitlink')" || die 1 "git diff-tree failed"
  uncommitted="$(uncommitted_files)" || die 1 "git status failed"
  tracked="$(git ls-files -z | tr '\0' '\n')" || die 1 "git ls-files failed"
  # the empty line separates the tracked list from the changed one
  printf '%s\n\n%s\n%s\n' "$tracked" "$committed" "$uncommitted" | LC_ALL=C awk '
    $0 == "" { sep = 1; next } # a later empty line (an empty list) is harmless
    /[[:cntrl:]]/ { next }
    { name = $0; sub(/.*\//, "", name); if (!($0 in seen)) { seen[$0] = 1; count[name]++ } }
    sep { changed[$0] = name }
    END {
      for (f in changed) {
        name = changed[f]
        # a root file is only its name; an empty pattern still marks the file as changed
        print f "\t" (name != f || count[name] == 1 ? f : "")
        if (name != f && count[name] == 1) print f "\t" name
      }
    }'
}
