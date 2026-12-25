# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # $repo is set by resolve_repo in lib.sh

new_worktree() {
  local branch base json dest default="" ls_out remote_exists="" f1 f2 f3
  case "${1:-}" in
    "") bad_usage "missing <branch>" ;;
    -h|--help) usage; exit 0 ;;
    -*) bad_usage "expected <branch> first, got option: $1 (options go after <branch>)" ;;
  esac
  branch="$1"
  shift
  base=""
  json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --base) { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--base requires a non-empty value"; base="$2"; shift 2 ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  git check-ref-format "refs/heads/$branch" || die 2 "invalid branch name: $branch"
  [ "$branch" != HEAD ] || die 2 "invalid branch name: $branch"
  [ -z "$base" ] || git check-ref-format "refs/heads/$base" || die 2 "invalid base branch: $base"

  resolve_repo
  worktree_dest "$branch"
  read_repo_conf
  ! git show-ref --verify --quiet "refs/heads/$branch" || die 4 "branch already exists: $branch"

  ls_out="$(git ls-remote --symref origin HEAD "refs/heads/$branch")" || die 4 "cannot read origin (unreachable or no access)"
  while IFS=$' \t' read -r f1 f2 f3; do
    if [ "$f1" = "ref:" ] && [ "$f3" = HEAD ]; then
      default="${f2#refs/heads/}"
    elif [ "$f1" != "ref:" ] && [ "$f2" = "refs/heads/$branch" ]; then
      remote_exists=1
    fi
  done <<<"$ls_out"
  [ -z "$remote_exists" ] || die 4 "branch already exists: $branch"

  if [ -z "$base" ]; then
    base="$default"
    [ -n "$base" ] || die 4 "cannot determine origin's default branch (pass --base)"
  fi
  echo "th-wt: fetching origin/$base" >&2
  fetch_origin_branch "$base" || die 4 "base branch not found on origin (or fetch failed): $base"
  # Re-checked after network calls: a concurrent creation at the same commit would otherwise be deleted by add_branch_worktree's rollback.
  ! git show-ref --verify --quiet "refs/heads/$branch" || die 4 "branch already exists: $branch"
  add_branch_worktree "$branch" "$dest" "refs/remotes/origin/$base"
  apply_repo_conf "$dest" "$branch"
  install_deps "$dest"
  index_codegraph "$dest"

  if [ "$json" = 1 ]; then
    print_created_json "$dest" "$branch"
  else
    print_created_summary "$dest" "$branch"
  fi
}
