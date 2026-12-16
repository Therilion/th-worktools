# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree

# Prints the commit branch $2 was created at (its oldest reflog entry) in repo $1;
# nothing without a reflog, or if expiry dropped the creation entry.
pr_branch_creation_oid() {
  git -C "$1" reflog show --format='%H %gs' "refs/heads/$2" 2>/dev/null \
    | LC_ALL=C awk '{ line = $0 } END { if (line != "") { $0 = line; if ($2 == "branch:" && $3 == "Created") print $1 } }'
}

review_restore() {
  local yes=0 json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --yes) yes=1; shift ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  resolve_pr_worktree

  local head_sha created
  head_sha="$(git -C "$pr_code_dir" rev-parse HEAD)" || die 1 "cannot resolve HEAD"
  created="$(pr_branch_creation_oid "$pr_code_dir" "review/pr-$pr_num" || true)"
  if [ -z "$created" ] || [ "$head_sha" != "$created" ]; then
    die 4 "HEAD moved after the PR; restore code/ by hand"
  fi

  local changed_raw paths=() p rc=0
  changed_raw="$(code_changed_paths)" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"
  if [ -n "$changed_raw" ]; then
    while IFS= read -r p; do
      [ -z "$p" ] || paths+=("$p")
    done <<<"$changed_raw"
  fi

  if [ "$yes" = 1 ] && [ "${#paths[@]}" -gt 0 ]; then
    git -C "$pr_code_dir" reset -q --hard "$created" || die 1 "git reset failed"
    git -C "$pr_code_dir" clean -fdq -e /.codegraph/ || die 1 "git clean failed"
    local remaining leftover=""
    remaining="$(code_changed_paths)" || rc=$?
    [ "$rc" = 0 ] || exit "$rc"
    if [ -n "$remaining" ]; then
      while IFS= read -r p; do
        [ -z "$p" ] || leftover="${leftover:+$leftover, }$p"
      done <<<"$remaining"
      [ -z "$leftover" ] || die 1 "code/ still has changes after restore: $leftover; remove them by hand"
    fi
  fi

  if [ "$json" = 1 ]; then
    local paths_json="[]"
    if [ "${#paths[@]}" -gt 0 ]; then
      paths_json="$(printf '%s\n' "${paths[@]}" | jq -R . | jq -s .)"
    fi
    if [ "$yes" = 1 ]; then
      jq -n --argjson restored "$paths_json" '{dry_run: false, restored: $restored}'
    else
      jq -n --argjson to_restore "$paths_json" '{dry_run: true, to_restore: $to_restore}'
    fi
  elif [ "$yes" = 0 ]; then
    if [ "${#paths[@]}" -eq 0 ]; then
      echo "th-review: code/ is clean" >&2
    else
      echo "th-review: dry-run (pass --yes to restore code/)" >&2
      for p in "${paths[@]}"; do
        echo "  $p" >&2
      done
    fi
  else
    local count="${#paths[@]}" word="files"
    [ "$count" -ne 1 ] || word="file"
    echo "th-review: restored $count $word" >&2
  fi
}
