# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # $repo is set by resolve_repo in lib.sh

# A relative core.hooksPath (husky: .husky/_) resolves inside the worktree, where the PR author controls the hooks: no git call in pr runs any.
git() { command git -c core.hooksPath=/dev/null "$@"; }

pr_worktree() {
  local n json=0 yes=0 dest meta oid fetched base shown_base
  local mode=create wt_info="" old_oid="" wt_branch="" status_out="" created="" after_pr=null
  local forced=false dry_run=false updated_json=null force_note=""
  # title and branch names come from the PR author: strip control characters (C0, DEL, C1) so they cannot drive the terminal
  local clean='def clean: explode | map(if . < 32 or . == 127 or (. >= 128 and . < 160) then 32 else . end) | implode;'
  n="${1:-}"
  case "$n" in
    -h|--help) usage; exit 0 ;;
    ""|*[!0-9]*|0*) bad_usage "<n> must be a positive integer without leading zeros: ${n:-(missing)}" ;;
  esac
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) json=1; shift ;;
      --yes) yes=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  resolve_repo
  dest="$(worktrees_root)pr-reviews/pr-$n/code"
  wt_info="$(worktree_at_path "$dest")"
  if [ -n "$wt_info" ]; then
    IFS=$'\t' read -r old_oid wt_branch <<<"$wt_info"
    if [ "$wt_branch" = "review/pr-$n" ]; then
      mode=update
    elif [ -z "$wt_branch" ]; then
      die 4 "$dest has a detached HEAD (expected branch review/pr-$n)"
    else
      die 4 "$dest is on branch $wt_branch (expected review/pr-$n)"
    fi
  else
    { [ ! -e "$dest" ] && [ ! -L "$dest" ]; } || die 4 "destination already exists: $dest"
    ! git show-ref --verify --quiet "refs/heads/review/pr-$n" || die 4 "branch already exists: review/pr-$n"
  fi

  if [ "$mode" = update ]; then
    [ -d "$dest" ] || die 4 "worktree directory is missing: $dest"
    status_out="$(wt_status "$dest" --untracked-files=no)" || die 1 "git status failed"
    [ -z "$status_out" ] || die 4 "review/pr-$n has uncommitted changes in $dest; run th-review restore there to list them (--yes undoes them)"
    created="$(branch_creation_oid "review/pr-$n")"
    [ -z "$created" ] || after_pr="$(git rev-list --count "$old_oid" --not "$created" --remotes=origin 2>/dev/null)" || after_pr=null
    if [ "$after_pr" = null ]; then
      die 4 "review/pr-$n commits after the PR are unknown (no creation entry in the reflog); close it with th-wt close review/pr-$n --force to discard them"
    elif [ "$after_pr" != 0 ]; then
      die 4 "review/pr-$n has $after_pr commit(s) of yours after the PR; close it with th-wt close review/pr-$n --force to discard them"
    fi
  fi

  command -v gh >/dev/null || die 3 "missing dependency: gh"

  meta="$(gh pr view "$n" -R "$repo" --json number,title,headRefName,baseRefName,headRefOid)" || die 4 "PR not found, not authenticated, or no access?"
  jq -e 'type == "object" and (.number | type == "number") and all(.title, .headRefName, .baseRefName; type == "string") and (.baseRefName | length > 0) and (.headRefOid | type == "string" and test("^([0-9a-f]{40}|[0-9a-f]{64})$"))' <<<"$meta" >/dev/null 2>&1 || die 4 "unexpected output from gh pr view"
  base="$(jq -r .baseRefName <<<"$meta")"
  # base goes into a refspec: refuse anything git would not accept as a branch name
  git check-ref-format "refs/heads/$base" || die 4 "unexpected output from gh pr view"
  # check-ref-format accepts C1 characters: messages use the cleaned name
  shown_base="$(jq -r "$clean .baseRefName | clean" <<<"$meta")"
  echo "th-wt: fetching origin refs/pull/$n/head" >&2
  git fetch -q --no-tags origin "refs/pull/$n/head" || die 4 "fetch of PR #$n failed (origin unreachable, no access, or the PR has no head ref)"
  # FETCH_HEAD is shared state (the base fetch below, an IDE auto-fetch...): trust only what gh reports, and only if the fetch brought exactly that commit
  oid="$(jq -r .headRefOid <<<"$meta")"
  fetched="$(git rev-parse FETCH_HEAD)"
  [ "$fetched" = "$oid" ] || die 4 "PR #$n head changed while opening it (gh: $oid, fetched: $fetched); try again"
  echo "th-wt: fetching origin/$shown_base" >&2
  fetch_origin_branch "$base" || die 4 "fetch of origin/$shown_base failed"

  if [ "$mode" = create ]; then
    add_branch_worktree "review/pr-$n" "$dest" "$oid"
    skip_pr_deps "$dest"
    index_codegraph "$dest"
  else
    deps=skipped
    codegraph=false
    if [ "$old_oid" != "$oid" ] && ! git merge-base --is-ancestor "$old_oid" "$oid" 2>/dev/null; then
      forced=true
    fi
    updated_json="$(jq -cn --arg from "$old_oid" --arg to "$oid" --argjson forced "$forced" '{from: $from, to: $to, forced: $forced}')"
    if [ "$yes" = 0 ]; then
      dry_run=true
    elif [ "$old_oid" != "$oid" ]; then
      echo "th-wt: updating worktree $dest (branch review/pr-$n)" >&2
      git -C "$dest" checkout -q --detach "$oid" || die 4 "cannot update $dest to ${oid:0:7} (untracked files would be overwritten?)"
      if ! git update-ref -d "refs/heads/review/pr-$n" "$old_oid"; then
        git -C "$dest" checkout -q "review/pr-$n" 2>/dev/null || true
        die 1 "could not update branch review/pr-$n"
      fi
      # Recreate the branch from detached HEAD so its reflog starts at the new PR head (restore and close rely on the oldest branch: Created entry).
      if ! git -C "$dest" checkout -q -b "review/pr-$n"; then
        { ! git show-ref --verify --quiet "refs/heads/review/pr-$n" || git -C "$dest" checkout -q "review/pr-$n" 2>/dev/null || true; }
        die 1 "deleted branch review/pr-$n but could not recreate it at ${oid:0:7}; recreate it with: git -C $dest checkout -b review/pr-$n"
      fi
      skip_pr_deps "$dest"
      sync_codegraph "$dest"
    fi
  fi

  if [ "$json" = 1 ]; then
    print_created_json "$dest" "review/pr-$n" | jq -c --argjson m "$meta" --argjson updated "$updated_json" --argjson dry_run "$dry_run" \
      '. + {pr: {number: $m.number, title: $m.title, head: $m.headRefName, base: $m.baseRefName}, updated: $updated, dry_run: $dry_run}'
  elif [ "$mode" = update ] && [ "$old_oid" = "$oid" ]; then
    echo "th-wt: review/pr-$n is already at the PR head ${oid:0:7}" >&2
  elif [ "$mode" = update ] && [ "$yes" = 0 ]; then
    [ "$forced" = false ] || force_note=" (force push)"
    echo "th-wt: dry-run: would update review/pr-$n from ${old_oid:0:7} to ${oid:0:7}${force_note}; pass --yes to update" >&2
  else
    jq -r --arg path "$dest" --arg deps "$deps" --argjson cg "$codegraph" --arg mode "$mode" --arg old7 "${old_oid:0:7}" --arg new7 "${oid:0:7}" --argjson forced "$forced" "$clean"'
      "  path:      \($path)\n  PR:        #\(.number) \(.title | clean)\n  branch:    \(.headRefName | clean)\n  base:      \(.baseRefName | clean)\n  deps:      \($deps)\n  codegraph: \(if $cg then "indexed" else "not indexed" end)"
      + if $mode == "update" then "\n  updated:   \($old7) -> \($new7)\(if $forced then " (force push)" else "" end)" else "" end' <<<"$meta" >&2
  fi
}
