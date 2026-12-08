# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # $repo is set by resolve_repo in lib.sh

checkout_worktree() {
  local branch dest remote json remote_heads busy_path porcelain in_use track=0 pr_copy=0
  case "${1:-}" in
    "") bad_usage "missing <branch>" ;;
    -h|--help) usage; exit 0 ;;
    -*) bad_usage "expected <branch> first, got option: $1 (options go after <branch>)" ;;
  esac
  branch="$1"
  shift
  remote=0
  json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --remote) remote=1; shift ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  git check-ref-format "refs/heads/$branch" || die 2 "invalid branch name: $branch"
  [ "$branch" != HEAD ] || die 2 "invalid branch name: $branch"

  resolve_repo
  worktree_dest "$branch"
  # review/pr-* is a local copy of a PR (kept by close --force): same rule as pr
  case "$branch" in review/pr-*) pr_copy=1 ;; esac
  [ "$pr_copy" = 1 ] || read_repo_conf

  if git show-ref --verify --quiet "refs/heads/$branch"; then
    porcelain="$(worktree_porcelain)" || exit 1
    busy_path="$(awk -v t="branch refs/heads/$branch" '/^worktree /{p=substr($0,10)} $0==t{print p}' <<<"$porcelain")"
    [ -z "$busy_path" ] || die 4 "branch $branch is already checked out in $busy_path"
    in_use="$(branch_in_use "$branch" "$porcelain" "")" || exit 1
    [ -z "$in_use" ] || die 4 "branch $branch is being ${in_use%%$'\t'*} in ${in_use#*$'\t'}"
    echo "th-wt: creating worktree $dest (branch $branch)" >&2
    git worktree add -q "$dest" "$branch" || die 1 "git worktree add failed"
  else
    if [ "$remote" = 1 ]; then
      remote_heads="$(git ls-remote --heads origin "refs/heads/$branch")" || die 4 "cannot read origin (unreachable or no access)"
      [ -n "$remote_heads" ] || die 4 "branch not found on origin: $branch"
      echo "th-wt: fetching origin/$branch" >&2
      fetch_origin_branch "$branch" || die 4 "fetch of origin/$branch failed"
    fi

    if git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
      add_branch_worktree "$branch" "$dest" "refs/remotes/origin/$branch"
      track=1
    else
      die 4 "branch not found: $branch (try --remote)"
    fi
  fi
  [ "$pr_copy" = 1 ] || apply_repo_conf "$dest" "$branch"
  # upstream config only after the conf passed, so a rejected worktree leaves nothing behind
  if [ "$track" = 1 ]; then
    git config "branch.$branch.remote" origin
    git config "branch.$branch.merge" "refs/heads/$branch"
  fi
  if [ "$pr_copy" = 1 ]; then skip_pr_deps "$dest"; else install_deps "$dest"; fi
  index_codegraph "$dest"

  if [ "$json" = 1 ]; then
    print_created_json "$dest" "$branch"
  else
    print_created_summary "$dest" "$branch"
  fi
}
