# shellcheck shell=bash

# Initialized here so values inherited from the environment cannot change behavior (undo_creation, print_created_json).
created_start=""
linked=()
deps_prefix=""
conf_found=()
conf_paths=()
conf_locs=()
conf_opt=()
conf_keep=()
conf_main=""
# Same for the settings load_config sets (a wt_root, install_deps_on or codegraph_mode or pr_limit in the environment is ignored).
wt_root=""
wt_porcelain=""
install_deps_on=1
codegraph_mode=auto
pr_limit=500

die() { echo "th-wt: $2" >&2; exit "$1"; }
# Prints only the subcommand's synopsis line from usage(); fields are compared, not regex-matched, and $cmd comes through ENVIRON (awk -v would expand backslash escapes), so 'n.w' or 'new x' never match 'new'.
bad_usage() {
  [ $# -eq 0 ] || echo "th-wt: $1" >&2
  usage | c="${cmd:-}" awk -v t="th-wt" '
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

# Validates the value $2 of config key $1. On success sets $cfg_value (the root expanded, without a trailing slash); on failure sets $reason and returns 1. Reads the caller's (load_config) locals via dynamic scope.
check_config_value() {
  local v="$2"
  cfg_value="$v"
  case "$1" in
    TH_WORKTREES_ROOT)
      case "$2" in *[[:cntrl:]]*) reason="TH_WORKTREES_ROOT must not contain control characters"; return 1 ;; esac
      case "$v" in \~/*) v="${HOME%/}/${v#\~/}" ;; esac
      v="${v%/}"
      # absolute only; wrapping in slashes catches '.', '..' and empty segments in one pattern
      case "$v" in
        /*) ;;
        *) reason="TH_WORKTREES_ROOT must be an absolute path or start with ~/, without '.', '..' or empty segments: $2"; return 1 ;;
      esac
      case "$v/" in
        *//*|*/./*|*/../*) reason="TH_WORKTREES_ROOT must be an absolute path or start with ~/, without '.', '..' or empty segments: $2"; return 1 ;;
      esac
      cfg_value="$v" ;;
    TH_INSTALL_DEPS)
      case "$2" in
        0|1) ;;
        *) reason="TH_INSTALL_DEPS must be 0 or 1: $2"; return 1 ;;
      esac ;;
    TH_CODEGRAPH)
      case "$2" in
        auto|off) ;;
        *) reason="TH_CODEGRAPH must be auto or off: $2"; return 1 ;;
      esac ;;
    TH_PR_LIMIT)
      case "$2" in
        ""|*[!0-9]*|0*) reason="TH_PR_LIMIT must be an integer >= 100: $2"; return 1 ;;
      esac
      if [ "$2" -lt 100 ]; then
        reason="TH_PR_LIMIT must be an integer >= 100: $2"
        return 1
      fi ;;
  esac
}

# Sets $wt_root (canonical, so it matches git's real paths), $install_deps_on and $codegraph_mode: environment variable (if non-empty) > $XDG_CONFIG_HOME/th-worktools/config > default.
# Validates everything first (exit 4, naming the file and line or the variable); the file is parsed line by line, never sourced.
load_config() {
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/config" line key n=0 reason cfg_value
  local file_root="" file_deps="" file_cg="" file_pr_limit=""
  if [ -f "$conf" ]; then
    # the last line may lack a newline
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1))
      line="${line%$'\r'}" # CRLF files
      case "$line" in ""|"#"*) continue ;; esac
      # neither the line nor the value of an unknown key is printed: it could be a secret
      case "$line" in *=*) ;; *) die 4 "$conf:$n: expected KEY=value" ;; esac
      key="${line%%=*}"
      case "$key" in
        TH_WORKTREES_ROOT|TH_INSTALL_DEPS|TH_CODEGRAPH|TH_PR_LIMIT) ;;
        ""|[[:digit:]]*|*[![:upper:][:digit:]_]*) die 4 "$conf:$n: invalid key (not shown)" ;;
        *) die 4 "$conf:$n: unknown key: $key" ;;
      esac
      check_config_value "$key" "${line#*=}" || die 4 "$conf:$n: $reason"
      case "$key" in
        TH_WORKTREES_ROOT) file_root="$cfg_value" ;;
        TH_INSTALL_DEPS) file_deps="$cfg_value" ;;
        TH_CODEGRAPH) file_cg="$cfg_value" ;;
        TH_PR_LIMIT) file_pr_limit="$cfg_value" ;;
      esac
    done < "$conf"
  fi
  wt_root="${file_root:-${HOME%/}/.worktrees}"
  install_deps_on="${file_deps:-1}"
  codegraph_mode="${file_cg:-auto}"
  pr_limit="${file_pr_limit:-500}"
  if [ -n "${TH_WORKTREES_ROOT:-}" ]; then
    check_config_value TH_WORKTREES_ROOT "$TH_WORKTREES_ROOT" || die 4 "TH_WORKTREES_ROOT (environment): $reason"
    wt_root="$cfg_value"
  fi
  if [ -n "${TH_INSTALL_DEPS:-}" ]; then
    check_config_value TH_INSTALL_DEPS "$TH_INSTALL_DEPS" || die 4 "TH_INSTALL_DEPS (environment): $reason"
    install_deps_on="$cfg_value"
  fi
  if [ -n "${TH_CODEGRAPH:-}" ]; then
    check_config_value TH_CODEGRAPH "$TH_CODEGRAPH" || die 4 "TH_CODEGRAPH (environment): $reason"
    codegraph_mode="$cfg_value"
  fi
  if [ -n "${TH_PR_LIMIT:-}" ]; then
    check_config_value TH_PR_LIMIT "$TH_PR_LIMIT" || die 4 "TH_PR_LIMIT (environment): $reason"
    pr_limit="$cfg_value"
  fi
  # resolved here, in the main shell, so a failure exits the whole command before anything is created
  cfg_value="$wt_root"
  wt_root="$(canonical_dir "$cfg_value")" || die 4 "cannot resolve the worktrees root: $cfg_value"
}

# Sets $repo (<owner>/<repo>) from remote.origin.url; loads the global config first.
resolve_repo() {
  local url
  load_config
  git rev-parse --git-dir >/dev/null 2>&1 || die 4 "not a git repository"
  url="$(git config --get remote.origin.url || true)"
  [ -n "$url" ] || die 4 "no 'origin' remote configured"
  repo="$(printf '%s' "$url" | sed -E 's#^(git@[^:]+:|https?://[^/]+/)##; s#\.git$##')"
  # supported URLs clear $url; the rest die with any <scheme>://user[:pass]@ masked
  case "/$repo/" in
    *[:@]*|*//*|*/./*|*/../*) ;;
    /*/*/) url="" ;;
  esac
  [ -z "$url" ] || die 4 "unsupported origin URL: $(printf '%s' "$url" | sed -E 's#^([^/]*://)[^/]*@#\1***@#')"
  wt_porcelain="$(worktree_porcelain)" || exit 1
  check_root_overlap
}

# git's worktree porcelain; exits 1 if git fails. In $(...) that only leaves the subshell: capture with '|| exit 1', never inside a condition.
worktree_porcelain() { git worktree list --porcelain || die 1 "git worktree list failed"; }

# True if worktree porcelain $1 has a worktree under root $2, on branch $3 if given.
# Kept out of $(...): bash 3.2 mis-parses case inside command substitution.
has_worktree_under() {
  local porcelain="$1" root="$2" branch="${3:-}" path="" line
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }" ;;
      "branch "*)
        case "$path" in "$root"*) ;; *) continue ;; esac
        if [ -z "$branch" ] || [ "$line" = "branch refs/heads/$branch" ]; then return 0; fi ;;
      detached)
        case "$path" in "$root"*) ;; *) continue ;; esac
        [ -n "$branch" ] || return 0 ;;
    esac
  done <<<"$porcelain"
  return 1
}

# Prints the commit branch $1 was created at (its oldest reflog entry); nothing without a reflog, or if expiry dropped the creation entry (the oldest left is then a later commit).
branch_creation_oid() { git reflog show --format='%H %gs' "refs/heads/$1" 2>/dev/null | tail -1 | awk '$2 == "branch:" && $3 == "Created" { print $1 }'; }

# Prints "<head_oid>\t<branch>" (branch empty if detached) for the worktree at resolved path $1 in porcelain $2 (default $wt_porcelain); nothing if none.
# Kept out of $(...): bash 3.2 mis-parses case inside command substitution.
worktree_at_path() {
  local target="$1" src="${2:-$wt_porcelain}" wt_path="" head="" line
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt_path="${line#worktree }"; head="" ;;
      "HEAD "*) head="${line#HEAD }" ;;
      "branch "*) [ "$wt_path" != "$target" ] || printf '%s\t%s\n' "$head" "${line#branch refs/heads/}" ;;
      detached) [ "$wt_path" != "$target" ] || printf '%s\t\n' "$head" ;;
    esac
  done <<<"$src"
}

# Prints "<rebased|bisected>\t<path>" for the first worktree, other than $3, in the middle of that on branch $1 (git lists it as detached); nothing if none. $2 is the worktree porcelain.
branch_in_use() {
  local common dir how head path base raw
  common="$(git rev-parse --git-common-dir)" || die 1 "git rev-parse --git-common-dir failed"
  for dir in "$common" "$common"/worktrees/*; do
    how=""
    for head in "$dir/rebase-merge/head-name" "$dir/rebase-apply/head-name"; do
      if [ -f "$head" ] && [ "$(<"$head")" = "refs/heads/$1" ]; then how=rebased; fi
    done
    head="$dir/BISECT_START"
    if [ -f "$head" ] && [ "$(<"$head")" = "$1" ]; then how=bisected; fi
    [ -n "$how" ] || continue
    if [ "$dir" = "$common" ]; then
      path="${2%%$'\n'*}"
      path="${path#worktree }"
    else
      # git does not list an entry without gitdir either
      [ -f "$dir/gitdir" ] || continue
      path="$(<"$dir/gitdir")"
      # relative with worktree.useRelativePaths, and the worktree directory may be gone
      case "$path" in
        /*) ;;
        *)
          base="$(cd -P "$dir" && pwd)" || die 1 "cannot resolve $dir"
          while [ "${path#../}" != "$path" ]; do path="${path#../}"; base="${base%/*}"; done
          # a separate variable: a failing $(...) would already have emptied $path
          raw="$base/$path"
          path="$(canonical_dir "$raw")" || path="$raw" ;;
      esac
      path="${path%/.git}"
    fi
    [ "$path" != "$3" ] || continue
    printf '%s\t%s\n' "$how" "$path"
    return 0
  done
}

# Exits 4 if the worktrees root of $repo and the main checkout contain one another; needs $repo, $wt_root and $wt_porcelain.
check_root_overlap() {
  local main root="$wt_root/$repo/"
  main="${wt_porcelain%%$'\n'*}"
  main="${main#worktree }"
  # trailing slash on both sides so /a/b does not match /a/bc
  case "$root" in "$main/"*) die 4 "worktrees root $wt_root/$repo overlaps the main checkout $main" ;; esac
  case "$main/" in "$root"*) die 4 "worktrees root $wt_root/$repo overlaps the main checkout $main" ;; esac
}

# Absolute path $1 with symlinks resolved, even if it does not exist yet: the deepest existing ancestor is resolved with cd -P and the missing tail is appended. $1 has no ., .. or empty segments.
canonical_dir() {
  local ancestor="$1" rest="" base
  while [ ! -d "$ancestor" ]; do
    # a symlink that is not a directory (dangling, loop, file) cannot be created through
    ! [ -L "$ancestor" ] || return 1
    rest="/${ancestor##*/}$rest"
    ancestor="${ancestor%/*}"
    [ -n "$ancestor" ] || ancestor=/
  done
  base="$(cd -P "$ancestor" && pwd)" || return 1
  [ "$base" != / ] || base=""
  printf '%s' "$base$rest"
}

# Where this repo's worktrees live; needs $repo from resolve_repo ($wt_root is already canonical).
worktrees_root() { printf '%s' "$wt_root/$repo/"; }

# Sets $dest for branch $1 and checks it does not already exist; needs $repo.
worktree_dest() {
  local name="${1//\//-}"
  # pr-reviews/ holds the PR worktrees; the check is on the normalized name so pr/reviews is reserved too
  [ "$name" != pr-reviews ] || die 2 "reserved branch name: $1 (pr-reviews is where PR worktrees live)"
  dest="$(worktrees_root)$name"
  { [ ! -e "$dest" ] && [ ! -L "$dest" ]; } || die 4 "destination already exists: $dest"
}

# Creates worktree $2 on a new branch $1 starting at commit-ish $3, with no upstream.
add_branch_worktree() {
  local start
  start="$(git rev-parse --verify -q "$3^{commit}")" || die 1 "git worktree add failed: no commit $3"
  created_start="$start"
  echo "th-wt: creating worktree $2 (branch $1)" >&2
  git worktree add --no-track -q -b "$1" "$2" "$start" && return 0
  # git creates the branch before some failures (e.g. the directory cannot be made); drop it so a retry does not hit
  # "branch already exists", but only while it still points at $start, so a branch made meanwhile by someone else survives
  git update-ref -d "refs/heads/$1" "$start" 2>/dev/null || true
  die 1 "git worktree add failed"
}

# Removes the fresh worktree $1 and, if this command created branch $2 ($created_start is its start commit), the branch while it still points there.
undo_creation() {
  if ! git worktree remove --force "$1" 2>/dev/null; then
    echo "th-wt: warning: could not remove the worktree $1; branch $2 kept" >&2
    return 0
  fi
  [ -z "$created_start" ] || git update-ref -d "refs/heads/$2" "$created_start" 2>/dev/null || true
}

# Checks one .conf entry against the files only (no worktree needed); on failure sets $reason and returns 1. Reads the caller's (read_conf_file) $action, $p, $extra and $dp_line via dynamic scope.
check_conf_entry() {
  if [ "$action" = deps-prefix ]; then
    if [ -z "$p" ] || [ -n "$extra" ]; then
      reason="expected 'deps-prefix <command>'"
      return 1
    fi
    case "$p" in
      */*) reason="deps-prefix must be a command name in PATH, without '/': $p"; return 1 ;;
    esac
    if [ -n "$dp_line" ]; then
      reason="duplicate deps-prefix (line $dp_line)"
      return 1
    fi
    return 0
  fi
  if [ "$action" = keep ]; then
    if [ -z "$p" ] || [ -n "$extra" ]; then
      reason="expected 'keep <branch>'"
      return 1
    fi
    if ! git check-ref-format --refspec-pattern "refs/heads/$p" >/dev/null 2>&1; then
      reason="keep must be a branch name or a pattern with a single '*': $p"
      return 1
    fi
    case "$p" in
      origin/*|refs/*|remotes/origin/*)
        reason="keep takes a local branch name, without 'origin/', 'refs/' or 'remotes/origin/' (use 'keep <branch>'): $p"
        return 1 ;;
    esac
    return 0
  fi
  if [ "$action" != link ] && [ "$action" != "link?" ]; then
    reason="unknown action '$action' (only 'link', 'link?', 'deps-prefix' and 'keep' are supported)"
    return 1
  fi
  if [ -z "$p" ] || [ -n "$extra" ]; then
    reason="expected '$action <path>'"
    return 1
  fi
  # wrapping in slashes catches absolute paths, '.', '..', empty segments and a trailing slash in one pattern
  case "/$p/" in
    //*|*//*|*/./*|*/../*)
      reason="path must be relative, without '.', '..' or empty segments and without a trailing slash: $p"
      return 1 ;;
  esac
  case "$p" in
    *[*?[]*) reason="globs are not supported: $p"; return 1 ;;
  esac
  # a linked node_modules would let pnpm/npm write through the symlink into the main checkout; letter case is covered by the caller's nocasematch
  case "/$p/" in
    */node_modules/*) reason="node_modules cannot be linked (the dependency install would write through the symlink into the main checkout): $p"; return 1 ;;
  esac
}

# Checks link path $1 against the fresh worktree $2; on failure sets $reason and returns 1.
check_conf_worktree() {
  local p="$1" dest="$2" rest d
  # a parent that is a tracked file or symlink would let mkdir/ln escape the worktree
  rest="$p"
  d=""
  while [ "$rest" != "${rest#*/}" ]; do
    d="${d:+$d/}${rest%%/*}"
    rest="${rest#*/}"
    if [ -L "$dest/$d" ] || { [ -e "$dest/$d" ] && [ ! -d "$dest/$d" ]; }; then
      reason="$p: parent $d in the worktree is not a directory"
      return 1
    fi
  done
  # asked before the link exists: git sees a path that is not there as a file, like the symlink it will become
  if ! git -C "$dest" check-ignore -q -- "$p"; then
    if git -C "$dest" check-ignore -q -- "$p/"; then
      reason="$p is ignored only as a directory ('$p/'); git sees a symlink as a file, so ignore '$p' without the trailing slash"
    else
      reason="$p is not ignored by git in the worktree (versioned, or missing from .gitignore)"
    fi
    return 1
  fi
}

# True if directory $1 is $2 or an ancestor of it; -ef compares device+inode (covers APFS case and Unicode normalization).
is_same_or_ancestor() {
  local a="$1" x="${2%/}"
  if [ ! -d "$a" ] || [ -z "$2" ]; then return 1; fi
  while [ -n "$x" ]; do
    if [ "$a" -ef "$x" ]; then return 0; fi
    x="${x%/*}"
  done
  [ "$a" -ef / ]
}

# Checks that link origin $conf_main/$1 resolves, is not inside $git_common_real (directories and files alike), and if a directory stays inside $main_real or strictly inside $home_real without containing the repo or overlapping $wt_root; on failure sets $reason and returns 1.
# Reads the caller's (read_repo_conf) $main_real, $home_real and $git_common_real via dynamic scope.
check_conf_origin() {
  local p="$1" src="$conf_main/$1" t cur target name="" git_check
  if [ ! -e "$src" ]; then
    reason="$p in the main checkout is a broken symlink or cannot be resolved"
    return 1
  fi
  # a file is judged by its real parent directory; $src is absolute and resolves (-e), so the chain ends
  cur="$src"
  if [ ! -d "$src" ]; then
    while [ -L "$cur" ]; do
      target="$(readlink -- "$cur")" || target=""
      case "$target" in
        "") reason="$p in the main checkout is a broken symlink or cannot be resolved"; return 1 ;;
        /*) cur="$target" ;;
        *) cur="${cur%/*}/$target" ;;
      esac
    done
    name="${cur##*/}"
    cur="${cur%/*}/"
  fi
  git_check="$(cd -P -- "$cur" 2>/dev/null && pwd)" || {
    reason="$p in the main checkout is a broken symlink or cannot be resolved"
    return 1
  }
  t="$git_check"
  [ -z "$name" ] || t="${git_check%/}/$name"
  if [ -n "$git_common_real" ] && is_same_or_ancestor "$git_common_real" "$git_check"; then
    reason="$p resolves to ${t//[[:cntrl:]]/ }: a linked path must not be the repo's git directory or be inside it"
    return 1
  fi
  # files outside the git directory are accepted without further checks
  [ -d "$src" ] || return 0
  if [ -n "$main_real" ]; then
    if is_same_or_ancestor "$main_real" "$t" && ! [ "$t" -ef "$main_real" ]; then
      # inside the main checkout only this repo's worktrees folder counts: the repo itself may live under the global root
      if [ -z "$wt_root" ] || { ! is_same_or_ancestor "$t" "$wt_root/$repo" && ! is_same_or_ancestor "$wt_root/$repo" "$t"; }; then
        return 0
      fi
    elif [ -n "$home_real" ] && [ "$home_real" != / ] && is_same_or_ancestor "$home_real" "$t" && ! [ "$t" -ef "$home_real" ] && ! is_same_or_ancestor "$t" "$main_real"; then
      if [ -z "$wt_root" ] || { ! is_same_or_ancestor "$t" "$wt_root" && ! is_same_or_ancestor "$wt_root" "$t"; }; then
        return 0
      fi
    fi
  fi
  reason="$p resolves to ${t//[[:cntrl:]]/ }: a linked directory must be inside the main checkout or strictly inside \$HOME, and must not contain the repo or overlap the worktrees root"
  return 1
}

# Reads one .conf file $1 (a bad line exits 4), adding to $conf_paths/$conf_locs/$conf_keep, $conf_opt (1 for 'link?') and $deps_prefix. The caller sets nocasematch.
read_conf_file() {
  local conf="$1" line action p extra reason opt i n=0 dp_line=""
  # the last line may lack a newline
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}" # CRLF files
    action="" p="" extra=""
    read -r action p extra <<<"$line"
    case "$action" in ""|"#"*) continue ;; esac
    check_conf_entry || die 4 "$conf:$n: $reason"
    if [ "$action" = deps-prefix ]; then
      deps_prefix="$p"
      dp_line="$n"
      continue
    fi
    if [ "$action" = keep ]; then
      conf_keep+=("$p")
      continue
    fi
    opt=0
    [ "$action" != "link?" ] || opt=1
    # the same path twice in one file is an error; the repo's entry takes the place (and the position) of the org's
    for ((i = 0; i < ${#conf_paths[@]}; i++)); do
      [[ $p == "${conf_paths[$i]}" ]] || continue
      if [[ ${conf_locs[$i]} == "$conf":* ]]; then die 4 "$conf:$n: $p overlaps ${conf_paths[$i]} (line ${conf_locs[$i]##*:})"; fi
      conf_paths[i]="$p"
      conf_locs[i]="$conf:$n"
      conf_opt[i]="$opt"
      continue 2
    done
    conf_paths+=("$p")
    conf_locs+=("$conf:$n")
    conf_opt+=("$opt")
  done < "$conf"
}

# Reads and statically validates the org .conf (repos/<owner>.conf) and then this repo's; sets $conf_found (the files that exist, org first), $conf_paths, $conf_locs (file:line), $conf_keep, $conf_main and $deps_prefix.
# A bad line exits 4. Needs $repo.
read_repo_conf() {
  local dir="${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/repos" conf i j p q hit where reason main_real home_real git_common git_common_real
  conf_found=()
  conf_paths=()
  conf_locs=()
  conf_opt=()
  conf_keep=()
  conf_main=""
  for conf in "$dir/${repo%/*}.conf" "$dir/$repo.conf"; do
    [ ! -f "$conf" ] || conf_found+=("$conf")
  done
  [ ${#conf_found[@]} -gt 0 ] || return 0
  conf_main="${wt_porcelain%%$'\n'*}"
  conf_main="${conf_main#worktree }"
  # case-insensitive matching: macOS filesystems are, so .wiki and .WIKI are the same path (on Linux docs/Docs are rejected as overlapping too, which is fail-safe)
  shopt -s nocasematch
  for conf in "${conf_found[@]}"; do read_conf_file "$conf"; done
  # only now, so that a repo 'link?' can relax an org 'link' of the same path
  drop_optional "$conf_main"
  # an entry equal to or under another would make ln write inside the main checkout; dropped entries do not count
  for ((j = 1; j < ${#conf_paths[@]}; j++)); do
    p="${conf_paths[$j]}"
    for ((i = 0; i < j; i++)); do
      q="${conf_paths[$i]}"
      hit=0
      case "$p/" in "$q"/*) hit=1 ;; esac
      case "$q/" in "$p"/*) hit=1 ;; esac
      if [ "$hit" = 1 ]; then
        where="${conf_locs[$i]}"
        if [ "${where%:*}" = "${conf_locs[$j]%:*}" ]; then where="line ${where##*:}"; fi
        die 4 "${conf_locs[$j]}: $p overlaps $q ($where)"
      fi
    done
  done
  shopt -u nocasematch
  # after the overlap check, so that an overlap is reported before a missing path
  if [ ${#conf_paths[@]} -gt 0 ]; then
    main_real="$(cd -P -- "$conf_main" 2>/dev/null && pwd)" || main_real=""
    home_real=""
    if [ -n "${HOME:-}" ]; then
      home_real="$(cd -P -- "$HOME" 2>/dev/null && pwd)" || home_real=""
    fi
    git_common="$(git rev-parse --git-common-dir)" || die 1 "git rev-parse --git-common-dir failed"
    [ -n "$git_common" ] || die 1 "git rev-parse --git-common-dir failed"
    git_common_real="$(cd -P -- "$git_common" 2>/dev/null && pwd)" || die 1 "cannot resolve $git_common"
  fi
  for ((i = 0; i < ${#conf_paths[@]}; i++)); do
    p="${conf_paths[$i]}"
    if [ ! -e "$conf_main/$p" ] && [ ! -L "$conf_main/$p" ]; then
      die 4 "${conf_locs[$i]}: $p does not exist in the main checkout ($conf_main)"
    fi
    check_conf_origin "$p" || die 4 "${conf_locs[$i]}: $reason"
  done
}

# Drops the 'link?' entries whose path is missing in the main checkout or versioned in directory $1: the org conf cannot know either, and a dropped entry must not count in the overlap check or clash with tracked files.
drop_optional() {
  local dir="$1" paths locs opts i
  paths=(${conf_paths[@]+"${conf_paths[@]}"})
  locs=(${conf_locs[@]+"${conf_locs[@]}"})
  opts=(${conf_opt[@]+"${conf_opt[@]}"})
  conf_paths=()
  conf_locs=()
  conf_opt=()
  for ((i = 0; i < ${#paths[@]}; i++)); do
    if [ "${opts[$i]}" = 1 ]; then
      if [ ! -e "$conf_main/${paths[$i]}" ] && [ ! -L "$conf_main/${paths[$i]}" ]; then continue; fi
      if git --literal-pathspecs -C "$dir" ls-files --error-unmatch -- "${paths[$i]}" >/dev/null 2>&1; then continue; fi
    fi
    conf_paths+=("${paths[$i]}")
    conf_locs+=("${locs[$i]}")
    conf_opt+=("${opts[$i]}")
  done
}

# Links the paths read_repo_conf stored into the fresh worktree $1 (branch $2) as symlinks to the main checkout; sets $linked.
# Checks every path against the worktree first and links only if all pass; any failure undoes the creation (exit 4 for a bad path, 1 for a link error).
apply_repo_conf() {
  local dest="$1" branch="$2" p reason i f
  [ ${#conf_found[@]} -gt 0 ] || return 0
  for f in "${conf_found[@]}"; do echo "th-wt: applying repo config $f" >&2; done
  drop_optional "$dest"
  for ((i = 0; i < ${#conf_paths[@]}; i++)); do
    check_conf_worktree "${conf_paths[$i]}" "$dest" || { undo_creation "$dest" "$branch"; die 4 "${conf_locs[$i]}: $reason"; }
  done
  for ((i = 0; i < ${#conf_paths[@]}; i++)); do
    p="${conf_paths[$i]}"
    { mkdir -p "$(dirname "$dest/$p")" && ln -s "$conf_main/$p" "$dest/$p"; } || { undo_creation "$dest" "$branch"; die 1 "cannot link $p in $dest"; }
    linked+=("$p")
  done
  for p in ${linked[@]+"${linked[@]}"}; do echo "th-wt: linked $p" >&2; done
}

# Sets $pm and $sub (the install command) from the lockfile in worktree $1; $pm stays empty if there is none (warns about lockfiles of other managers).
detect_pm() {
  local f
  pm=""
  if [ -f "$1/pnpm-lock.yaml" ]; then
    pm=pnpm
    sub=(install --frozen-lockfile)
  elif [ -f "$1/package-lock.json" ]; then
    pm=npm
    sub=(ci)
  else
    for f in yarn.lock bun.lock bun.lockb Cargo.lock uv.lock poetry.lock; do
      [ ! -f "$1/$f" ] || echo "th-wt: warning: unsupported lockfile $f; dependencies not installed in $1" >&2
    done
  fi
}

# Installs the dependencies of worktree $1 from its lockfile; sets $deps. A failed install only warns: the worktree is already there.
install_deps() {
  local dest="$1" pm sub shown bin=
  deps=skipped
  detect_pm "$dest"
  [ -n "$pm" ] || return 0
  if [ "$install_deps_on" = 0 ]; then
    echo "th-wt: dependency install disabled (TH_INSTALL_DEPS=0); dependencies not installed in $dest" >&2
    return 0
  fi
  if ! command -v "$pm" >/dev/null; then
    echo "th-wt: warning: $pm not found in PATH; skipping dependency install in $dest" >&2
    return 0
  fi
  # type -P looks only at executables in PATH: th-wt runs non-interactive and never sees shell functions or aliases
  if [ -n "$deps_prefix" ]; then
    bin="$(type -P "$deps_prefix" || true)"
    # a relative entry in PATH ('.' or empty) gives a relative path: it would resolve in the worktree, i.e. branch code
    case "$bin" in
      /*) ;;
      *)
        echo "th-wt: warning: deps-prefix $deps_prefix is not an executable in PATH (shell functions and aliases do not count); dependencies not installed in $dest" >&2
        return 0 ;;
    esac
  fi
  shown="${deps_prefix:+$deps_prefix }$pm ${sub[*]}"
  echo "th-wt: installing dependencies ($shown)" >&2
  # stdout is reserved for --json and there is no terminal to answer prompts; argv, never eval
  if (cd "$dest" && ${bin:+"$bin"} "$pm" "${sub[@]}" >&2 </dev/null); then
    deps="$pm"
  else
    deps=failed
    echo "th-wt: warning: $pm install failed in $dest; run '$shown' there manually" >&2
  fi
}

# PR worktrees never install: the PR's own .npmrc, packageManager and scripts would run its author's code. Sets $deps and tells how to install by hand.
skip_pr_deps() {
  local dest="$1" pm sub
  deps=skipped
  detect_pm "$dest"
  [ -z "$pm" ] || echo "th-wt: warning: dependencies not installed: PR code is untrusted; if you trust it, run '$pm ${sub[*]}' in $dest" >&2
}

# Runs codegraph subcommand $3... on worktree $1 (display name $2 for failure warnings); sets $codegraph=true on success.
run_codegraph() {
  local dest="$1" action="$2"
  shift 2
  # stdout is reserved for --json and there is no terminal to answer prompts
  # codegraph's telemetry and update check are network access: opt-in only
  # empty NO_WATCH: codegraph installs git hooks in the shared .git only when it is '1'; empty DIR: the kit checks .codegraph
  if CODEGRAPH_TELEMETRY=0 CODEGRAPH_NO_UPDATE_CHECK=1 CODEGRAPH_NO_WATCH='' CODEGRAPH_DIR='' codegraph "$@" "$dest" >&2 </dev/null; then
    codegraph=true
  else
    echo "th-wt: warning: codegraph $action failed in $dest; run 'codegraph $*' there manually" >&2
  fi
}

# Indexes worktree $1 with codegraph if installed and not disabled (TH_CODEGRAPH=off); sets $codegraph. A failed init only warns: the worktree is already there.
index_codegraph() {
  local dest="$1"
  codegraph=false
  [ "$codegraph_mode" = off ] && return 0
  command -v codegraph >/dev/null || return 0
  # a link (e.g. from the repo .conf) or committed files other than a regular .gitignore (a symlink would be written through): init would say "Already initialized" and index nothing, or reuse a crafted db
  if [ -L "$dest/.codegraph" ] || { [ -e "$dest/.codegraph" ] && { [ ! -d "$dest/.codegraph" ] || [ -n "$(find "$dest/.codegraph" -mindepth 1 -maxdepth 1 ! \( -name .gitignore -type f \) -print -quit)" ]; }; }; then
    echo "th-wt: warning: .codegraph already exists in $dest; not indexed" >&2
    return 0
  fi
  echo "th-wt: indexing with codegraph (may take a few minutes)" >&2
  run_codegraph "$dest" init init -y
}

# Brings worktree $1's codegraph index up to date: syncs the one the kit made; anything else (no index yet, or one that is not ours) goes through index_codegraph. Sets $codegraph.
sync_codegraph() {
  local dest="$1" tracked
  codegraph=false
  [ "$codegraph_mode" = off ] && return 0
  command -v codegraph >/dev/null || return 0
  # ours: a real directory where git tracks at most a regular .gitignore, so the db did not come from the PR
  tracked="$(git -C "$dest" ls-files -- .codegraph)" || tracked=unknown
  if [ ! -L "$dest/.codegraph" ] && [ ! -L "$dest/.codegraph/.gitignore" ] && [ -f "$dest/.codegraph/codegraph.db" ] && [ ! -L "$dest/.codegraph/codegraph.db" ] && { [ -z "$tracked" ] || [ "$tracked" = .codegraph/.gitignore ]; }; then
    echo "th-wt: syncing codegraph index" >&2
    run_codegraph "$dest" sync sync
  else
    index_codegraph "$dest"
  fi
}

# Prints the created worktree object as JSON; needs $repo, $deps, $codegraph and $linked.
print_created_json() {
  # ${linked[@]+...}: bash 3.2 fails on an empty or unset array under set -u (pr and review/pr-* never set it)
  # not --args: jq would take a path starting with '-' as an option; paths cannot contain newlines (they come from read lines); with no paths printf emits one empty line, hence the select
  jq -n --arg path "$1" --arg branch "$2" --arg repo "$repo" --arg deps "$deps" --argjson codegraph "$codegraph" --argjson linked "$(printf '%s\n' ${linked[@]+"${linked[@]}"} | jq -nRc '[inputs | select(length > 0)]')" '{path: $path, branch: $branch, repo: $repo, linked: $linked, deps: $deps, codegraph: $codegraph}'
}

# Prints the created worktree summary to stderr (the text counterpart of print_created_json); needs $deps, $codegraph and $linked.
print_created_summary() {
  local l="" p cg="not indexed"
  for p in ${linked[@]+"${linked[@]}"}; do l="${l:+$l, }$p"; done
  [ "$codegraph" != true ] || cg=indexed
  printf '  path:      %s\n  branch:    %s\n  linked:    %s\n  deps:      %s\n  codegraph: %s\n' "$1" "$2" "${l:-none}" "$deps" "$cg" >&2
}

# Local default ref (e.g. refs/remotes/origin/main) from refs/remotes/origin/HEAD; empty if unset. Offline.
local_default_branch() { git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null || true; }

# Prints origin's default branch (empty if origin's HEAD is not a symref); fails only if origin cannot be read.
origin_default_branch() {
  local head_ref
  head_ref="$(git ls-remote --symref origin HEAD)" || return 1
  printf '%s\n' "$head_ref" | awk '/^ref:/ { sub("refs/heads/", "", $2); print $2 }'
}

# Fetches origin's branch $1 into refs/remotes/origin/$1; the caller decides the exit code.
fetch_origin_branch() {
  git fetch -q --no-tags origin "+refs/heads/$1:refs/remotes/origin/$1"
}

# --remote prelude shared by list and close: checks gh, fetches origin's default branch and reads PRs. Sets $default (refs/remotes/origin/<branch>) and $prs in the caller; needs $repo. $1 = PR limit, $2 = only PRs from this head branch (optional).
load_remote() {
  local limit="${1:-$pr_limit}" head="${2:-}" base filter=()
  [ -z "$head" ] || filter=(--head "$head")
  command -v gh >/dev/null || die 3 "missing dependency: gh"
  base="$(origin_default_branch)" || die 4 "cannot read origin (unreachable or no access)"
  [ -n "$base" ] || die 4 "cannot determine origin's default branch"
  fetch_origin_branch "$base" || die 4 "fetch of origin/$base failed"
  default="refs/remotes/origin/$base"
  # ${filter[@]+...}: bash 3.2 fails on an empty array under set -u
  prs="$(gh pr list -R "$repo" --state all --limit "$limit" ${filter[@]+"${filter[@]}"} --json number,state,baseRefName,headRefName,headRefOid,isCrossRepository)" || die 4 "gh pr list failed (not authenticated, or no access to GitHub or $repo?)"
  jq -e 'type == "array" and all(.[]; type == "object")' <<<"$prs" >/dev/null 2>&1 || die 4 "unexpected output from gh pr list"
}

# True if $1 (a trailing / is dropped) is a symlink, or a directory with nothing but symlinks and directories in it.
only_links() {
  local f="${1%/}" hit
  [ -L "$f" ] && return 0
  [ -d "$f" ] || return 1
  # a find error (unreadable subdir) keeps the entry listed: it may hold real files
  hit="$(find "$f" ! -type l ! -type d -print -quit 2>/dev/null)" && [ -z "$hit" ]
}

# git status of worktree $1 (more git status flags after it) as \1-separated entries, without what codegraph leaves in .codegraph/: its untracked dir and its ignored files. Tracked changes there (it may have a committed .gitignore) still show. tr because $(...) drops NUL bytes.
wt_status() {
  local path="$1"
  shift
  git --no-optional-locks -C "$path" status --porcelain -z "$@" | tr '\0' '\1' | awk 'BEGIN { RS = ORS = "\001" } !/^([?][?] \.codegraph\/|!! \.codegraph(\/.*)?)$/'
}

# One JSON object per line for each worktree under $1, only the one matching branch or path $5 if given (kept out of $(...): bash 3.2 mis-parses case inside it).
# If $6 is true, passes --ignored to git status and includes ignored entries (excluding only_links) in .ignored.
list_rows() {
  local root="$1" default="$2" prs="$3" remote="$4" only="${5:-}" with_ignored="${6:-false}" path="" line head="" dirty missing ref="" name="" detached=false locked=false merged rc out pr oid ahead ignored ent ign
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }"; head=""; ref=""; name=""; detached=false; locked=false ;;
      "HEAD "*) head="${line#HEAD }" ;;
      "branch "*) ref="${line#branch }"; name="${ref#refs/heads/}" ;;
      detached) detached=true; ref="$head"; name="" ;;
      locked|"locked "*) locked=true ;;
      "")
        [ -n "$path" ] || continue
        if { [ -z "$ref" ] && [ "$detached" = false ]; } || { case "$path" in "$root"*) false ;; *) true ;; esac; } || { [ -n "$only" ] && [ "$name" != "$only" ] && [ "$path" != "$only" ]; }; then
          path=""
          continue
        fi
        dirty=false
        missing=false
        ignored="[]"
        if [ -d "$path" ]; then
          if [ "$with_ignored" = true ]; then
            if out="$(wt_status "$path" --ignored --untracked-files=normal 2>/dev/null)"; then
              ign=""
              while IFS= read -r -d $'\1' ent; do
                case "$ent" in
                  '!! '*) only_links "$path/${ent:3}" || ign="$ign${ent:3}"$'\1' ;;
                  ?*) dirty=true ;;
                esac
              done <<<"$out"
              [ -z "$ign" ] || ignored="$(printf '%s' "$ign" | jq -R -s -c 'split("\u0001") | map(select(length > 0))')"
            else
              dirty=null
              ignored=null
            fi
          elif out="$(wt_status "$path" --untracked-files=normal 2>/dev/null)"; then
            [ -z "$out" ] || dirty=true
          else
            dirty=null
          fi
        else
          missing=true
          dirty=null
        fi
        merged=null
        if [ -n "$default" ]; then
          rc=0
          git merge-base --is-ancestor "$ref" "$default" 2>/dev/null || rc=$?
          # 0 = ancestor, 1 = not; anything else (unborn branch, missing default) = unknown
          case "$rc" in 0) merged=true ;; 1) merged=false ;; esac
        fi
        pr=null
        ahead=null
        # the PR is looked up once per row, and only for branches git does not already contain
        if [ "$remote" = true ] && [ -n "$name" ] && [ "$merged" != true ]; then
          pr="$(jq -c --arg b "$name" '[.[] | select(.headRefName == $b and (.isCrossRepository | not))] | max_by(.number)' <<<"$prs")"
          oid="$(jq -r '.headRefOid // empty' <<<"$pr")"
          if [ -n "$oid" ]; then
            rc=0
            git merge-base --is-ancestor "$ref" "$oid" 2>/dev/null || rc=$?
            # 0 = ancestor, 1 = local commits after the PR head; anything else (no PR head, or not fetched) = unknown
            case "$rc" in 0) ahead=false ;; 1) ahead=true ;; esac
          fi
        fi
        jq -cn --arg path "$path" --arg branch "$name" --argjson dirty "$dirty" --argjson merged "$merged" --argjson missing "$missing" --argjson locked "$locked" --argjson remote "$remote" --argjson pr "$pr" --argjson ahead "$ahead" --argjson with_ignored "$with_ignored" --argjson ignored "$ignored" \
          '{path: $path, branch: (if $branch == "" then null else $branch end), dirty: $dirty, merged: $merged, missing: $missing, locked: $locked}
           + if $remote then {pr: ($pr | if . == null then null else {number, state, base: .baseRefName, ahead: $ahead} end)} else {} end
           + if $with_ignored then {ignored: $ignored} else {} end'
        path="" ;;
    esac
  done <<<"$wt_porcelain"$'\n'
}
