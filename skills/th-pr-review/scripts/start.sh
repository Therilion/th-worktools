# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree, resolve_base, read_state

review_start() {
  local base_arg="" json=0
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
  local state_file="$pr_dir/state.json"
  read_state "$state_file"
  # without --base, keep the base already recorded: origin/HEAD could differ and force a rotation
  if [ -z "$base_arg" ] && [ -n "$state_json" ]; then
    base_arg="$(printf '%s' "$state_json" | jq -r '.base')"
  fi
  resolve_base "$base_arg"

  local created=0 rotated=0 prev_rev_moved="" rev_after today head_sha
  if [ -z "$state_json" ]; then
    created=1
    today="$(date +%Y-%m-%d)"
    state_json="$(jq -n \
      --argjson pr "$pr_num" \
      --arg repo "$repo" \
      --arg base "$base_name" \
      --arg dt "$today" \
      '{
        pr: $pr,
        repo: $repo,
        base: $base,
        current: {
          revision: 1,
          head_sha: null,
          base_sha: null,
          date: $dt,
          event: null,
          published: false,
          review_url: null
        },
        history: []
      }')"
    write_state_atomic "$state_file" "$state_json"
  else
    head_sha="$(git -C "$pr_code_dir" rev-parse HEAD)" || die 1 "cannot resolve HEAD"
    local cur_rev has_head cur_head cur_base is_pub
    cur_rev="$(printf '%s' "$state_json" | jq -r '.current.revision')"
    has_head="$(printf '%s' "$state_json" | jq -r 'if .current.head_sha != null then "1" else "0" end')"
    cur_head="$(printf '%s' "$state_json" | jq -r '.current.head_sha // ""')"
    cur_base="$(printf '%s' "$state_json" | jq -r '.current.base_sha // ""')"
    is_pub="$(printf '%s' "$state_json" | jq -r 'if .current.published == true or .current.review_url != null then "1" else "0" end')"

    if [ "$has_head" = 1 ]; then
      if [ "$is_pub" = 1 ] || [ "$cur_head" != "$head_sha" ] || [ "$cur_base" != "$base_sha" ]; then
        rotated=1
      fi
    fi

    if [ "$rotated" = 1 ]; then
      local report_file="$pr_dir/report.md"
      local comments_file="$pr_dir/comments.md"
      local draft_file="$pr_dir/comments.draft.md"
      local report_v="$pr_dir/report.v${cur_rev}.md"
      local comments_v="$pr_dir/comments.v${cur_rev}.md"

      if { [ -e "$report_file" ] || [ -L "$report_file" ]; } && { [ -e "$report_v" ] || [ -L "$report_v" ]; }; then
        die 4 "report.v${cur_rev}.md already exists; move it away and run th-review start again"
      fi
      if { [ -e "$comments_file" ] || [ -L "$comments_file" ]; } && { [ -e "$comments_v" ] || [ -L "$comments_v" ]; }; then
        die 4 "comments.v${cur_rev}.md already exists; move it away and run th-review start again"
      fi

      if [ -e "$report_file" ] || [ -L "$report_file" ]; then
        mv "$report_file" "$report_v" || die 1 "cannot archive report.md"
      fi
      if [ -e "$comments_file" ] || [ -L "$comments_file" ]; then
        mv "$comments_file" "$comments_v" || die 1 "cannot archive comments.md"
      fi
      rm -f "$draft_file" || die 1 "cannot remove comments.draft.md"

      prev_rev_moved="$cur_rev"
      local new_rev=$((cur_rev + 1))
      today="$(date +%Y-%m-%d)"
      state_json="$(printf '%s' "$state_json" | jq \
        --arg base "$base_name" \
        --argjson rev "$new_rev" \
        --arg dt "$today" \
        '.history += [.current]
         | .base = $base
         | .current = {
             revision: $rev,
             head_sha: null,
             base_sha: null,
             date: $dt,
             event: null,
             published: false,
             review_url: null
           }')"
      write_state_atomic "$state_file" "$state_json"
    fi
  fi

  rev_after="$(printf '%s' "$state_json" | jq -r '.current.revision')"

  if [ "$json" = 1 ]; then
    local rotated_json=false prev_rev prev_report="" prev_comments="" same_diff_json=null
    if [ "$rotated" = 1 ]; then
      rotated_json=true
    fi
    prev_rev="$(printf '%s' "$state_json" | jq -r 'if (.history | length) > 0 then .history[-1].revision else "" end')"
    if [ -n "$prev_rev" ]; then
      if [ -f "$pr_dir/report.v${prev_rev}.md" ]; then
        prev_report="$pr_dir/report.v${prev_rev}.md"
      fi
      if [ -f "$pr_dir/comments.v${prev_rev}.md" ]; then
        prev_comments="$pr_dir/comments.v${prev_rev}.md"
      fi
      local prev_base prev_head
      prev_base="$(printf '%s' "$state_json" | jq -r '.history[-1].base_sha // ""')"
      prev_head="$(printf '%s' "$state_json" | jq -r '.history[-1].head_sha // ""')"
      same_diff_json="$(same_pr_diff "$prev_base" "$prev_head" "$base_sha" "$head_sha")"
    fi
    printf '%s' "$state_json" | jq \
      --argjson rotated "$rotated_json" \
      --argjson same_diff "$same_diff_json" \
      --arg rep "$prev_report" \
      --arg com "$prev_comments" \
      '{
        revision: .current.revision,
        rotated: $rotated,
        same_diff: $same_diff,
        previous: (
          if (.history | length) == 0 then null
          else (.history[-1] | {
            revision: .revision,
            head_sha: .head_sha,
            base_sha: .base_sha,
            report: (if $rep != "" then $rep else null end),
            comments: (if $com != "" then $com else null end),
            published: .published,
            review_url: .review_url
          })
          end
        )
      }'
  else
    if [ "$created" = 1 ]; then
      echo "th-review: revision 1 (created state.json)" >&2
    elif [ "$rotated" = 1 ]; then
      echo "th-review: opened revision $rev_after; revision $prev_rev_moved moved to history" >&2
    else
      echo "th-review: revision $rev_after (unchanged)" >&2
    fi
  fi
}
