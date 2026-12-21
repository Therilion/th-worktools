# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree, check_word_limits, read_state

# Formats a GitHub review rejection message (<orig> without "th-review: "), explaining known 422 causes
# or annotating unknown rejections when the PR head moved since the draft.
format_publish_rejection() {
  local orig="$1" head_changed="$2" draft_sha="$3" pr_sha="$4"
  case "$orig" in
    *"one pending review per pull request"*)
      printf '%s\n' "GitHub rejected the review: you already have a pending review on this PR; submit or delete it on GitHub, then run publish again ($orig)"
      ;;
    *"approve your own pull request"*|*"request changes on your own pull request"*)
      printf '%s\n' "GitHub rejected the review: you cannot approve or request changes on your own PR; set event: COMMENT in comments.md, then run publish again ($orig)"
      ;;
    *)
      if [ "$head_changed" = true ]; then
        printf '%s\n' "$orig (PR head moved since the draft: $draft_sha -> $pr_sha)"
      else
        printf '%s\n' "$orig"
      fi
      ;;
  esac
}

review_publish() {
  local pending=0 yes=0 json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --pending) pending=1; shift ;;
      --yes) yes=1; shift ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done
  command -v gh >/dev/null || die 3 "missing dependency: gh"
  resolve_pr_worktree
  require_clean_code

  local state_file="$pr_dir/state.json"
  read_state "$state_file"
  require_unpublished

  local draft_file="$pr_dir/comments.draft.md"
  { [ -n "$state_json" ] && [ -f "$draft_file" ] && [ -r "$draft_file" ]; } || die 4 "no draft; run th-review draft first"
  local state_head_sha
  state_head_sha="$(printf '%s' "$state_json" | jq -r '.current.head_sha // ""')"
  [ -n "$state_head_sha" ] || die 4 "no draft; run th-review draft first"

  local comments_file="$pr_dir/comments.md"
  { [ -f "$comments_file" ] && [ -r "$comments_file" ]; } || die 4 "comments.md not found"

  local state_base_sha
  state_base_sha="$(printf '%s' "$state_json" | jq -r '.current.base_sha // ""')"
  [ -n "$state_base_sha" ] || die 4 "state.json is not valid; fix or remove it"

  local head_sha
  head_sha="$(git -C "$pr_code_dir" rev-parse HEAD)" || die 1 "cannot resolve HEAD"
  [ "$head_sha" = "$state_head_sha" ] || die 4 "HEAD moved since the draft; run th-review draft again"

  local parsed rc=0
  parsed="$(parse_comments_md "$comments_file")" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"

  validate_diff_lines "$state_base_sha" "$parsed"
  check_word_limits "$parsed"

  local draft_parsed
  draft_parsed="$(parse_comments_md "$draft_file")" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"

  local changes_json
  changes_json="$(printf '%s' "$parsed" | jq -c --argjson draft "$draft_parsed" '
    def ckey: if .start_line then "\(.path):\(.start_line)-\(.line)" else "\(.path):\(.line)" end;
    ($draft.comments | map({key: ckey, value: .body}) | from_entries) as $dmap
    | (.comments | map({key: ckey, value: .body}) | from_entries) as $cmap
    | . as $cur
    | ([ $cur.comments[] | (ckey) as $k |
         if ($dmap | has($k)) then
           if $dmap[$k] != .body then {kind: "edited", key: $k, before: $dmap[$k], after: .body} else empty end
         else
           {kind: "added", key: $k, before: null, after: .body}
         end
       ]
       + [ $draft.comments[] | (ckey) as $k |
         if ($cmap | has($k) | not) then {kind: "removed", key: $k, before: .body, after: null} else empty end
       ]
       + (if $draft.event != $cur.event then [{kind: "event", key: null, before: $draft.event, after: $cur.event}] else [] end)
       + (if $draft.summary != $cur.summary then [{kind: "summary", key: null, before: $draft.summary, after: $cur.summary}] else [] end)
      )
  ')"

  local gh_out="" pr_meta
  run_gh_capture "gh pr view failed" gh pr view "$pr_num" --repo "$repo" --json headRefOid,state
  pr_meta="$gh_out"
  printf '%s' "$pr_meta" | jq -e '
    type == "object"
    and (.headRefOid | type == "string" and test("^([0-9a-f]{40}|[0-9a-f]{64})$"))
    and (.state | type == "string" and length > 0)
  ' >/dev/null 2>&1 || die 4 "unexpected output from gh pr view"

  local pr_head_oid pr_state head_changed confirm
  pr_head_oid="$(printf '%s' "$pr_meta" | jq -r '.headRefOid')"
  pr_state="$(printf '%s' "$pr_meta" | jq -r '.state')"

  if [ "$pr_head_oid" != "$head_sha" ]; then
    head_changed=true
  else
    head_changed=false
  fi

  local draft_count inline_changed
  draft_count="$(printf '%s' "$draft_parsed" | jq '.comments | length')"
  inline_changed="$(printf '%s' "$changes_json" | jq '[.[] | select(.kind == "added" or .kind == "removed" or .kind == "edited")] | length')"
  local denom="$draft_count"
  [ "$denom" -ge 1 ] || denom=1
  if [ "$head_changed" = true ] || [ "$pr_state" != "OPEN" ] || [ $((10 * inline_changed)) -gt $((3 * denom)) ]; then
    confirm=true
  else
    confirm=false
  fi

  local file_event n_comments out_event_json pending_json
  file_event="$(printf '%s' "$parsed" | jq -r '.event')"
  n_comments="$(printf '%s' "$parsed" | jq '.comments | length')"
  if [ "$pending" = 1 ]; then
    out_event_json="null"
    pending_json=true
  else
    out_event_json="$(printf '%s' "$file_event" | jq -R .)"
    pending_json=false
  fi

  local review_url=""
  if [ "$yes" = 0 ]; then
    if [ "$json" = 0 ]; then
      local display_event="$file_event" n_changes
      if [ "$pending" = 1 ]; then
        display_event="pending (no event)"
      fi
      n_changes="$(printf '%s' "$changes_json" | jq 'length')"
      {
        echo "th-review: dry-run (pass --yes to publish)"
        echo "  event:        $display_event"
        echo "  comments:     $n_comments"
        echo "  changes:      $n_changes"
        echo "  head_changed: $head_changed"
        echo "  confirm:      $confirm"
      } >&2
      if [ "$n_changes" -gt 0 ]; then
        printf '%s' "$changes_json" | jq -r '.[] | "  - \(.kind)\(if .key then " \(.key)" else "" end)"' >&2
      fi
      return 0
    fi
  else
    local payload
    payload="$(printf '%s' "$parsed" | jq -c \
      --arg cid "$head_sha" \
      --argjson pending "$pending_json" \
      '{commit_id: $cid}
       + (if $pending then {} else {event: .event} end)
       + (if .summary != "" then {body: .summary} else {} end)
       + {comments: [.comments[] | {path: .path, body: .body, line: .line, side: "RIGHT"} + (if .start_line then {start_line: .start_line, start_side: "RIGHT"} else {} end)]}
      ')"

    local api_err_file api_rc=0 orig="" msg=""
    api_err_file="$(mktemp "${TMPDIR:-/tmp}/th-gh.XXXXXX")" || die 1 "cannot create temporary file"
    gh_out="$(
      run_gh_capture "gh api failed" gh api -X POST "repos/$repo/pulls/$pr_num/reviews" --input - <<< "$payload" 2>"$api_err_file"
      printf '%s' "$gh_out"
    )" || api_rc=$?
    if [ "$api_rc" != 0 ]; then
      orig="$(cat "$api_err_file")"
      rm -f "$api_err_file"
      orig="${orig#th-review: }"
      if [ "$api_rc" = 4 ]; then
        msg="$(format_publish_rejection "$orig" "$head_changed" "$head_sha" "$pr_head_oid")"
        die 4 "$msg"
      fi
      die "$api_rc" "$orig"
    fi
    rm -f "$api_err_file"
    if ! review_url="$(printf '%s' "$gh_out" | jq -er '.html_url | select(type == "string" and length > 0)' 2>/dev/null)"; then
      die 1 "review was posted (unknown url) but state.json was not updated; check GitHub before retrying"
    fi

    local published_json new_state
    if [ "$pending" = 1 ]; then
      published_json=false
    else
      published_json=true
    fi
    if ! new_state="$(printf '%s' "$state_json" | jq \
      --argjson ev "$out_event_json" \
      --argjson pub "$published_json" \
      --arg url "$review_url" \
      '.current.event = $ev | .current.published = $pub | .current.review_url = $url' 2>/dev/null)" \
      || ! ( write_state_atomic "$state_file" "$new_state" ); then
      die 1 "review was posted ($review_url) but state.json was not updated; check GitHub before retrying"
    fi

    if [ "$pending" = 1 ]; then
      echo "th-review: pending review created: $review_url" >&2
    else
      echo "th-review: review published: $review_url" >&2
    fi
  fi

  if [ "$json" = 1 ]; then
    jq -n \
      --argjson event "$out_event_json" \
      --argjson pending "$pending_json" \
      --argjson comments "$n_comments" \
      --argjson changes "$changes_json" \
      --argjson head_changed "$head_changed" \
      --argjson confirm "$confirm" \
      --argjson warnings "$warnings_json" \
      --arg review_url "$review_url" \
      '{event: $event, pending: $pending, comments: $comments, changes: $changes, head_changed: $head_changed, confirm: $confirm, warnings: $warnings} + (if $review_url != "" then {review_url: $review_url} else {} end)'
  fi
}
