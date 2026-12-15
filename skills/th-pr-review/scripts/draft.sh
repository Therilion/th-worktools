# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree, resolve_base, check_word_limits, read_state

review_draft() {
  local base_arg="" json=0 rc=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --base)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--base requires a branch name"
        case "$2" in -*) bad_usage "--base requires a branch name, got option: $2" ;; esac
        base_arg="$2"
        shift 2 ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  resolve_pr_worktree
  require_clean_code
  local comments_file="$pr_dir/comments.md"
  local draft_file="$pr_dir/comments.draft.md"
  local state_file="$pr_dir/state.json"
  { [ -f "$comments_file" ] && [ -r "$comments_file" ]; } || die 4 "comments.md not found"

  read_state "$state_file"
  # without --base, keep the base already recorded: origin/HEAD could differ and make start rotate
  if [ -z "$base_arg" ] && [ -n "$state_json" ]; then
    base_arg="$(printf '%s' "$state_json" | jq -r '.base')"
  fi
  resolve_base "$base_arg"

  local parsed
  parsed="$(parse_comments_md "$comments_file")" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"

  validate_diff_lines "refs/remotes/$base" "$parsed"

  require_unpublished
  local revision=1
  if [ -n "$state_json" ]; then
    revision="$(printf '%s' "$state_json" | jq -r '.current.revision')"
  fi

  check_word_limits "$parsed"

  local head_sha today new_state
  head_sha="$(git -C "$pr_code_dir" rev-parse HEAD)" || die 1 "cannot resolve HEAD"
  today="$(date +%Y-%m-%d)"
  if [ -z "$state_json" ]; then
    new_state="$(jq -n \
      --argjson pr "$pr_num" \
      --arg repo "$repo" \
      --arg base "$base_name" \
      --argjson rev "$revision" \
      --arg head "$head_sha" \
      --arg bsha "$base_sha" \
      --arg dt "$today" \
      '{
        pr: $pr,
        repo: $repo,
        base: $base,
        current: {
          revision: $rev,
          head_sha: $head,
          base_sha: $bsha,
          date: $dt,
          event: null,
          published: false,
          review_url: null
        },
        history: []
      }')"
  else
    new_state="$(printf '%s' "$state_json" | jq \
      --arg base "$base_name" \
      --arg head "$head_sha" \
      --arg bsha "$base_sha" \
      --arg dt "$today" \
      '.base = $base | .current.head_sha = $head | .current.base_sha = $bsha | .current.date = $dt')"
  fi

  [ ! -d "$draft_file" ] || die 1 "cannot replace $draft_file"
  local tmp_draft
  tmp_draft="$(mktemp "${draft_file}.XXXXXX")" || die 1 "cannot create temporary file for comments.draft.md"
  if ! cp "$comments_file" "$tmp_draft"; then
    rm -f "$tmp_draft"
    die 1 "cannot write $draft_file"
  fi
  mv -f "$tmp_draft" "$draft_file" || { rm -f "$tmp_draft"; die 1 "cannot replace $draft_file"; }

  write_state_atomic "$state_file" "$new_state"

  local event n_comments word_c="comments"
  event="$(printf '%s' "$parsed" | jq -r '.event')"
  n_comments="$(printf '%s' "$parsed" | jq '.comments | length')"
  if [ "$json" = 1 ]; then
    jq -n \
      --arg event "$event" \
      --argjson comments "$n_comments" \
      --arg draft "$draft_file" \
      --argjson revision "$revision" \
      --argjson warnings "$warnings_json" \
      '{event: $event, comments: $comments, draft: $draft, revision: $revision, warnings: $warnings}'
  else
    [ "$n_comments" != 1 ] || word_c="comment"
    echo "th-review: draft saved ($n_comments $word_c, $event, revision $revision)" >&2
  fi
}
