# shellcheck shell=bash

die() { echo "th-review: $2" >&2; exit "$1"; }
# Fields are compared as strings, not regexes, and $cmd comes through ENVIRON (awk -v would expand backslash escapes), so an unknown $cmd like "dr.ft" or "draft x" matches no usage line.
bad_usage() {
  [ $# -eq 0 ] || echo "th-review: $1" >&2
  usage | c="${cmd:-}" awk -v t="th-review" '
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

# True when $1 is an <owner>/<repo> as th-wt accepts it from the origin URL: two or more segments, none empty, '.' or '..', no ':' or '@'.
repo_slug_ok() {
  case "/$1/" in
    *[:@]*|*//*|*/./*|*/../*) return 1 ;;
    /*/*/) return 0 ;;
  esac
  return 1
}

# Resolves the PR worktree from the current directory: branch review/pr-<n> and path .../pr-reviews/pr-<n>/code.
# Sets $pr_num, $pr_code_dir, $pr_dir, and $repo (owner/repo from origin). Exits 4 otherwise.
resolve_pr_worktree() {
  local branch n_branch url
  pr_code_dir="$(git rev-parse --show-toplevel 2>/dev/null)" || die 4 "not a PR worktree; open it with th-wt pr <n>"
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
  branch="$(git -C "$pr_code_dir" symbolic-ref --short HEAD 2>/dev/null || true)"
  case "$branch" in
    review/pr-*) n_branch="${branch#review/pr-}" ;;
    *) die 4 "not a PR worktree; open it with th-wt pr <n>" ;;
  esac
  case "$n_branch" in
    ""|*[!0-9]*|0*) die 4 "not a PR worktree; open it with th-wt pr <n>" ;;
  esac
  case "$pr_code_dir" in
    */pr-reviews/pr-"$n_branch"/code) ;;
    *) die 4 "not a PR worktree; open it with th-wt pr <n>" ;;
  esac
  # shellcheck disable=SC2034 # read by callers (draft.sh, publish.sh)
  pr_num="$n_branch"
  # shellcheck disable=SC2034 # read by callers
  pr_dir="${pr_code_dir%/code}"

  url="$(git -C "$pr_code_dir" config --get remote.origin.url || true)"
  [ -n "$url" ] || die 4 "no 'origin' remote configured"
  repo="$(printf '%s' "$url" | sed -E 's#^(git@[^:]+:|https?://[^/]+/)##; s#\.git$##')"
  # any <scheme>://user[:pass]@ is masked
  repo_slug_ok "$repo" || die 4 "unsupported origin URL: $(printf '%s' "$url" | sed -E 's#^([^/]*://)[^/]*@#\1***@#')"
}

# Resolves $base (origin/<branch>), $base_name (<branch>), and $base_sha from $1 (or local refs/remotes/origin/HEAD).
# Needs $pr_code_dir from resolve_pr_worktree. Offline: only local refs.
resolve_base() {
  local ref
  if [ -n "${1:-}" ]; then
    ref="refs/remotes/origin/$1"
    git -C "$pr_code_dir" show-ref --verify -q "$ref" || die 4 "no local ref for base: origin/$1"
  else
    ref="$(git -C "$pr_code_dir" symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null || true)"
    case "$ref" in refs/remotes/origin/*) ;; *) die 4 "no default branch for origin; pass --base" ;; esac
    git -C "$pr_code_dir" show-ref --verify -q "$ref" || die 4 "no default branch for origin; pass --base"
  fi
  base="${ref#refs/remotes/}"
  # shellcheck disable=SC2034 # read by callers
  base_name="${base#origin/}"
  # shellcheck disable=SC2034 # read by callers
  base_sha="$(git -C "$pr_code_dir" rev-parse "$ref")" || die 1 "cannot resolve $ref"
}

COMMENTS_AWK=""
IFS= read -r -d '' COMMENTS_AWK <<'AWK' || true
function trim(s) {
  sub(/^[ \t]+/, "", s)
  sub(/[ \t]+$/, "", s)
  return s
}
function fail(line, msg) {
  print "th-review: " fname ":" line ": " msg > "/dev/stderr"
  err = 1
  exit 4
}
function trim_blank_lines(txt,  n, arr, i, start, end, out) {
  n = split(txt, arr, "\n")
  start = 1
  while (start <= n && arr[start] ~ /^[ \t]*$/) start++
  end = n
  while (end >= start && arr[end] ~ /^[ \t]*$/) end--
  out = ""
  for (i = start; i <= end; i++) out = (i == start ? "" : out "\n") arr[i]
  return out
}
function finish_comment(  b) {
  if (!in_comment) return
  b = trim_blank_lines(cur_body)
  if (b == "") fail(cur_src_line, "comment has no body")
  nc++
  c_path[nc] = cur_path
  c_line[nc] = cur_line
  c_start[nc] = cur_start
  c_src[nc] = cur_src_line
  c_body[nc] = b
  in_comment = 0
  cur_body = ""
}
BEGIN {
  fm = 0
  fm_done = 0
  has_event = 0
  section = ""
  has_inline = 0
  has_summary = 0
  summary_line = 0
  in_comment = 0
  fence = 0
  fence_line = 0
  nc = 0
  summary = ""
  err = 0
}
{
  line = $0
  sub(/\r$/, "", line)
  gsub(/[\036\037]/, " ", line)

  if (NR == 1) {
    if (line ~ /^---[ \t]*$/) { fm = 1; next }
    fail(1, "missing front-matter")
  }

  if (fm) {
    if (line ~ /^---[ \t]*$/) {
      if (!has_event) fail(NR, "missing 'event' in front-matter")
      fm = 0
      fm_done = 1
      next
    }
    if (line ~ /^##([ \t]|$)/) fail(NR, "unterminated front-matter")
    if (line ~ /^[ \t]*$/ || line ~ /^[ \t]*#/) next
    pos = index(line, ":")
    if (pos == 0) fail(NR, "expected 'event: <COMMENT|APPROVE|REQUEST_CHANGES>'")
    key = trim(substr(line, 1, pos - 1))
    if (key != "event") fail(NR, "unknown front-matter key '" key "' (only 'event' is allowed)")
    if (has_event) fail(NR, "duplicate 'event' key")
    val = substr(line, pos + 1)
    sub(/#.*$/, "", val)
    val = trim(val)
    if (val != "COMMENT" && val != "APPROVE" && val != "REQUEST_CHANGES") {
      fail(NR, "invalid event '" val "' (expected COMMENT, APPROVE, or REQUEST_CHANGES)")
    }
    event = val
    has_event = 1
    next
  }

  # Track fenced code blocks inside sections
  if (fence) {
    if (line ~ "^ ? ? ?" fch "+[ \t]*$") {
      tline = line
      sub(/^ +/, "", tline)
      sub(/[ \t]+$/, "", tline)
      if (length(tline) >= flen) fence = 0
    }
    if (in_comment) cur_body = (cur_body == "" ? "" : cur_body "\n") line
    else if (section == "summary") summary = (summary == "" ? "" : summary "\n") line
    next
  }
  if (line ~ /^ ? ? ?(```+|~~~+)/) {
    tline = line
    sub(/^[ ]+/, "", tline)
    fch = substr(tline, 1, 1)
    if (fch == "`") match(tline, /^`+/); else match(tline, /^~+/)
    flen = RLENGTH
    if (fch != "`" || index(substr(tline, flen + 1), "`") == 0) {
      fence = 1
      fence_line = NR
      if (in_comment) cur_body = (cur_body == "" ? "" : cur_body "\n") line
      else if (section == "summary") summary = (summary == "" ? "" : summary "\n") line
      else fail(NR, "unexpected content outside section")
      next
    }
  }

  if (line ~ /^###([ \t]|$)/) {
    if (section != "inline") fail(NR, "comment header '###' outside '## Inline'")
    finish_comment()
    spec = trim(substr(line, 4))
    # Split at the last colon
    last_colon = 0
    for (i = length(spec); i >= 1; i--) {
      if (substr(spec, i, 1) == ":") { last_colon = i; break }
    }
    if (last_colon == 0) fail(NR, "expected '### <path>:<line>'")
    p = trim(substr(spec, 1, last_colon - 1))
    lspec = trim(substr(spec, last_colon + 1))
    if (p == "") fail(NR, "missing file path in comment header")
    if (lspec ~ /^[1-9][0-9]*$/) {
      sline = ""
      eline = lspec + 0
      ckey = p ":" eline
    } else if (lspec ~ /^[1-9][0-9]*-[1-9][0-9]*$/) {
      dash = index(lspec, "-")
      sline = substr(lspec, 1, dash - 1) + 0
      eline = substr(lspec, dash + 1) + 0
      if (sline >= eline) fail(NR, "invalid line range '" lspec "' (start must be less than end)")
      ckey = p ":" sline "-" eline
    } else {
      fail(NR, "invalid line specification '" lspec "'")
    }
    if (ckey in seen_key) fail(NR, "duplicate comment for " ckey "; merge them")
    seen_key[ckey] = 1
    in_comment = 1
    cur_path = p
    cur_line = eline
    cur_start = sline
    cur_src_line = NR
    cur_body = ""
    next
  }

  if (line ~ /^##([ \t]|$)/) {
    h = trim(substr(line, 3))
    if (h == "Inline") {
      if (has_inline) fail(NR, "duplicate '## Inline' section")
      finish_comment()
      section = "inline"
      has_inline = 1
    } else if (h == "Summary") {
      if (has_summary) fail(NR, "duplicate '## Summary' section")
      finish_comment()
      section = "summary"
      has_summary = 1
      summary_line = NR
    } else {
      fail(NR, "unknown section '## " h "' (only '## Inline' and '## Summary' are allowed)")
    }
    next
  }

  if (in_comment) {
    cur_body = (cur_body == "" ? "" : cur_body "\n") line
  } else if (section == "summary") {
    summary = (summary == "" ? "" : summary "\n") line
  } else if (line !~ /^[ \t]*$/) {
    fail(NR, "unexpected content outside section")
  }
}
END {
  if (err) exit 4
  if (NR == 0) fail(1, "missing front-matter")
  if (fm || !fm_done) fail(NR, "unterminated front-matter")
  if (fence) fail(fence_line, "unterminated code block")
  finish_comment()
  summary = trim_blank_lines(summary)
  if ((event == "COMMENT" || event == "REQUEST_CHANGES") && (!has_summary || summary == "")) {
    fail((has_summary ? summary_line : NR), "'## Summary' is required for " event)
  }
  printf "%s\037%s", event, summary
  for (i = 1; i <= nc; i++) {
    printf "\036%s\037%s\037%s\037%s\037%s", c_path[i], c_line[i], c_start[i], c_src[i], c_body[i]
  }
}
AWK

# Parses comments.md ($1) into JSON {event, comments: [{path, line, start_line?, body, src_line}], summary}.
# Prints errors to stderr and exits 4 on invalid format.
parse_comments_md() {
  local file="$1" raw rc=0
  { [ -f "$file" ] && [ -r "$file" ]; } || die 4 "cannot read $file"
  raw="$(LC_ALL=C awk -v fname="${file##*/}" "$COMMENTS_AWK" "$file")" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"
  printf '%s' "$raw" | jq -Rs '
    split("\u001e")
    | (.[0] | split("\u001f")) as $hdr
    | (.[1:] | map(
        split("\u001f")
        | {path: .[0], line: (.[1] | tonumber), body: .[4], src_line: (.[3] | tonumber)}
          + (if .[2] != "" then {start_line: (.[2] | tonumber)} else {} end)
      )) as $comments
    | {event: $hdr[0], comments: $comments, summary: ($hdr[1] // "")}
  '
}

# Prints 'path\tstart\tend' per new-side hunk (count > 0) of merge-base($1, HEAD)..HEAD with -U$2.
# Exits 4 if merge-base fails, 1 if git diff fails.
diff_new_hunks() {
  local base_ref="$1" context_lines="$2" mb
  mb="$(git -C "$pr_code_dir" merge-base "$base_ref" HEAD 2>/dev/null)" || die 4 "no merge base between $base_ref and HEAD"
  git -C "$pr_code_dir" -c core.quotePath=false diff "-U${context_lines}" --inter-hunk-context=0 --diff-algorithm=default --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ "$mb" HEAD \
    | LC_ALL=C awk '
      /^diff --git / { in_hdr = 1; cur = ""; expect_plus = 0; next }
      in_hdr && /^--- / { expect_plus = 1; next }
      expect_plus && /^\+\+\+ b\// { cur = substr($0, 7); sub(/\t$/, "", cur); expect_plus = 0; in_hdr = 0; next }
      expect_plus && /^\+\+\+ \/dev\/null/ { cur = ""; expect_plus = 0; in_hdr = 0; next }
      { expect_plus = 0 }
      /^@@ / && cur != "" {
        in_hdr = 0
        s = $0
        sub(/^@@ [^+]+\+/, "", s)
        sub(/ @@.*/, "", s)
        if (index(s, ",") > 0) {
          split(s, a, ",")
          st = a[1] + 0
          cnt = a[2] + 0
        } else {
          st = s + 0
          cnt = 1
        }
        if (cnt > 0) printf "%s\t%d\t%d\n", cur, st, st + cnt - 1
      }
    ' || die 1 "git diff failed"
}

# Prints the files (modes, blobs, paths) that merge-base($1, $2)..$2 changes; fails if a commit is missing.
# GIT_NO_LAZY_FETCH: in a partial clone git would fetch the missing commit. --ignore-submodules=none: .gitmodules can hide a moved submodule.
pr_diff_tree() {
  local mb
  mb="$(GIT_NO_LAZY_FETCH=1 git -C "$pr_code_dir" merge-base "$1" "$2" 2>/dev/null)" || return 1
  GIT_NO_LAZY_FETCH=1 git -C "$pr_code_dir" diff-tree -r --raw --ignore-submodules=none "$mb" "$2" 2>/dev/null
}

# Prints true if the PR diff of base $1 and head $2 is identical to that of base $3 and head $4, false if not,
# null if git cannot tell. A base change to a file the PR also touches counts as different.
same_pr_diff() {
  local old new
  if ! old="$(pr_diff_tree "$1" "$2")" || ! new="$(pr_diff_tree "$3" "$4")"; then
    echo null
  elif [ "$old" = "$new" ]; then
    echo true
  else
    echo false
  fi
}

# Validates all inline comments in parsed JSON ($2) against the new-side hunks of merge-base($1, HEAD)..HEAD.
# Exits 4 with '<path>:<line> is outside the diff; move it to the summary' on any out-of-diff line or range.
validate_diff_lines() {
  local base_ref="$1" parsed="$2" hunks entry path line start_line label ok
  hunks="$(diff_new_hunks "$base_ref" 3)" || exit $?
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    path="${entry%%$'\t'*}"
    entry="${entry#*$'\t'}"
    start_line="${entry%%$'\t'*}"
    entry="${entry#*$'\t'}"
    line="${entry%%$'\t'*}"
    label="${entry#*$'\t'}"
    ok="$(printf '%s\n' "$hunks" | LC_ALL=C awk -F'\t' -v p="$path" -v s="$start_line" -v e="$line" '
      $1 == p && ($2 + 0) <= (s + 0) && (e + 0) <= ($3 + 0) { found = 1; exit }
      END { print (found ? 1 : 0) }
    ')"
    [ "$ok" = 1 ] || die 4 "$label is outside the diff; move it to the summary"
  done < <(printf '%s' "$parsed" | jq -r '.comments[] | "\(.path)\t\(.start_line // .line)\t\(.line)\t\(if .start_line then "\(.path):\(.start_line)-\(.line)" else "\(.path):\(.line)" end)"')
}

# Counts whitespace-separated words in $1.
count_words() {
  printf '%s\n' "$1" | LC_ALL=C awk '{ n += NF } END { print n + 0 }'
}

# Checks word limits (>80 per inline comment, >350 for summary) on parsed JSON ($1).
# Prints warnings to stderr and sets $warnings_json to a JSON array of warning strings.
check_word_limits() {
  local parsed="$1" warnings=() item label body wc summary_text w
  local count
  count="$(printf '%s' "$parsed" | jq '.comments | length')"
  local i=0
  while [ "$i" -lt "$count" ]; do
    item="$(printf '%s' "$parsed" | jq -c --argjson i "$i" '.comments[$i]')"
    label="$(printf '%s' "$item" | jq -r 'if .start_line then "\(.path):\(.start_line)-\(.line)" else "\(.path):\(.line)" end')"
    body="$(printf '%s' "$item" | jq -r '.body')"
    wc="$(count_words "$body")"
    if [ "$wc" -gt 80 ]; then
      w="$label has $wc words (limit 80)"
      echo "th-review: warning: $w" >&2
      warnings+=("$w")
    fi
    i=$((i + 1))
  done
  summary_text="$(printf '%s' "$parsed" | jq -r '.summary')"
  if [ -n "$summary_text" ]; then
    wc="$(count_words "$summary_text")"
    if [ "$wc" -gt 350 ]; then
      w="summary has $wc words (limit 350)"
      echo "th-review: warning: $w" >&2
      warnings+=("$w")
    fi
  fi
  if [ "${#warnings[@]}" -eq 0 ]; then
    # shellcheck disable=SC2034 # read by callers
    warnings_json="[]"
  else
    # shellcheck disable=SC2034 # read by callers
    warnings_json="$(printf '%s\n' "${warnings[@]}" | jq -R . | jq -s .)"
  fi
}

# Reads and validates state.json ($1). Sets $state_json (empty if file does not exist).
# Exits 4 if the file exists and is invalid JSON or missing required §5.4 fields.
read_state() {
  local file="$1"
  state_json=""
  [ -e "$file" ] || return 0
  { [ -f "$file" ] && [ -r "$file" ]; } || die 4 "state.json is not valid; fix or remove it"
  jq -e '
    type == "object"
    and (.pr | type == "number")
    and (.repo | type == "string")
    and (.base | type == "string")
    and (.current | (
      type == "object"
      and (.revision | type == "number" and floor == . and . >= 1)
      and has("head_sha") and ((.head_sha == null) or (.head_sha | type == "string"))
      and has("base_sha") and ((.base_sha == null) or (.base_sha | type == "string"))
      and ((.head_sha == null) == (.base_sha == null))
      and (.date | type == "string")
      and has("event") and ((.event == null) or (.event | type == "string"))
      and (.published | type == "boolean")
      and has("review_url") and ((.review_url == null) or (.review_url | type == "string"))
    ))
    and (.history | type == "array")
    and all(.history[]; type == "object" and (.revision | type == "number" and floor == . and . >= 1))
  ' "$file" >/dev/null 2>&1 || die 4 "state.json is not valid; fix or remove it"
  # shellcheck disable=SC2034 # read by callers
  state_json="$(jq -c '.' "$file")"
}

# Exits 4 if $state_json is non-empty and the current revision is already published or pending.
require_unpublished() {
  [ -n "${state_json:-}" ] || return 0
  local is_pub rev_url
  is_pub="$(printf '%s' "$state_json" | jq -r 'if .current.published == true or .current.review_url != null then "1" else "0" end')"
  if [ "$is_pub" = 1 ]; then
    rev_url="$(printf '%s' "$state_json" | jq -r '.current.review_url // ""')"
    die 4 "review already published: $rev_url; run th-review start for a new revision"
  fi
}

# Atomically writes JSON ($2) to state.json ($1) via mktemp + mv.
write_state_atomic() {
  local file="$1" content="$2" tmp
  tmp="$(mktemp "${file}.XXXXXX")" || die 1 "cannot create temporary file for state.json"
  if ! printf '%s\n' "$content" | jq '.' > "$tmp"; then
    rm -f "$tmp"
    die 1 "cannot write state.json"
  fi
  mv -f "$tmp" "$file" || { rm -f "$tmp"; die 1 "cannot replace state.json"; }
}

# Runs gh ($@), capturing stdout into $gh_out. Exits 4 with gh's stderr (or fallback $1) on failure.
run_gh_capture() {
  local fallback="$1" err_file rc=0 err_msg=""
  shift
  err_file="$(mktemp "${TMPDIR:-/tmp}/th-gh.XXXXXX")" || die 1 "cannot create temporary file"
  gh_out="$("$@" 2>"$err_file")" || rc=$?
  if [ -s "$err_file" ]; then
    err_msg="$(cat "$err_file")"
  fi
  rm -f "$err_file"
  if [ "$rc" != 0 ]; then
    local api_msg=""
    if [ -n "$gh_out" ]; then
      api_msg="$(printf '%s' "$gh_out" | jq -r '
        if type == "object" then
          [
            (.message // empty | select(type == "string" and length > 0)),
            ((.errors // []) | if type == "array" then .[] else empty end | if type == "string" then . elif type == "object" then (.message // empty) else empty end | select(type == "string" and length > 0))
          ] | join(": ")
        else empty end
      ' 2>/dev/null || true)"
    fi
    if [ -n "$err_msg" ] && [ -n "$api_msg" ]; then
      die 4 "$err_msg: $api_msg"
    fi
    if [ -n "$err_msg" ]; then
      die 4 "$err_msg"
    fi
    if [ -n "$api_msg" ]; then
      die 4 "$api_msg"
    fi
    if [ -n "$gh_out" ]; then
      die 4 "$gh_out"
    fi
    die 4 "$fallback"
  fi
}

# Prints changed or untracked paths of $pr_code_dir, one per line, excluding untracked .codegraph/.
# On renames/copies, prints only the new path. Exits 1 if git status fails.
code_changed_paths() {
  local raw rc=0
  raw="$(git --no-optional-locks -C "$pr_code_dir" status --porcelain -z --untracked-files=normal | tr '\0' '\1')" || rc=$?
  [ "$rc" = 0 ] || die 1 "git status failed"
  [ -n "$raw" ] || return 0
  printf '%s' "$raw" | LC_ALL=C awk '
    BEGIN { RS = "\001"; skip = 0 }
    {
      if (skip) { skip = 0; next }
      if ($0 == "") next
      if ($0 == "?? .codegraph/") next
      if (substr($0, 1, 2) ~ /[RC]/) skip = 1
      print substr($0, 4)
    }
  '
}

# Exits 4 if $pr_code_dir has uncommitted or untracked changes (ignoring untracked .codegraph/).
require_clean_code() {
  local changed rc=0
  changed="$(code_changed_paths)" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"
  [ -z "$changed" ] || die 4 "code/ has uncommitted changes; run th-review restore to list them (--yes undoes them)"
}

# Verifies via gh that PR $pr_num in $repo is not from a fork (exits 4 on fork or gh failure).
require_same_repo_pr() {
  local gh_out="" is_cross
  run_gh_capture "gh pr view failed" gh pr view "$pr_num" --repo "$repo" --json isCrossRepository
  printf '%s' "$gh_out" | jq -e 'type == "object" and (.isCrossRepository | type == "boolean")' >/dev/null 2>&1 || die 4 "unexpected output from gh pr view"
  is_cross="$(printf '%s' "$gh_out" | jq -r '.isCrossRepository')"
  [ "$is_cross" != "true" ] || die 4 "refusing to run code from a fork"
}

# Sets $pm and $sub (the install command) from the lockfile in worktree $1; $pm stays empty if there is none.
detect_pm() {
  pm=""
  if [ -f "$1/pnpm-lock.yaml" ]; then
    pm=pnpm
    # shellcheck disable=SC2034 # read by callers
    sub=(install --frozen-lockfile)
  elif [ -f "$1/package-lock.json" ]; then
    pm=npm
    # shellcheck disable=SC2034 # read by callers
    sub=(ci)
  fi
}

# Reads optional review.conf, validating every line. Sets $deps_prefix when an entry matches $repo's owner and $conf_test_cmd when one matches $repo.
read_review_conf() {
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/review.conf"
  local line action target cmd extra target_lc repo_lc n=0 i
  local seen_targets=() seen_lines=()
  deps_prefix=""
  conf_test_cmd=""
  { [ -e "$conf" ] || [ -L "$conf" ]; } || return 0
  { [ -f "$conf" ] && [ -r "$conf" ]; } || die 4 "cannot read $conf"
  repo_lc="$(printf '%s' "$repo" | LC_ALL=C tr '[:upper:]' '[:lower:]')"

  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    action="" target="" cmd="" extra=""
    read -r action target cmd <<<"$line" || true
    case "$action" in
      ""|"#"*) continue ;;
      deps-prefix)
        read -r cmd extra <<<"$cmd" || true
        { [ -n "$target" ] && [ -n "$cmd" ] && [ -z "$extra" ]; } || die 4 "$conf:$n: expected 'deps-prefix <owner> <command>'"
        case "$cmd" in
          */*) die 4 "$conf:$n: deps-prefix must be a command name in PATH, without '/': $cmd" ;;
        esac ;;
      test)
        # a command that is only a comment would exit 0 without testing anything
        case "$cmd" in ""|"#"*) die 4 "$conf:$n: expected 'test <owner>/<repo> <command>'" ;; esac
        { repo_slug_ok "$target" && [[ "$target" != *.[Gg][Ii][Tt] ]]; } || die 4 "$conf:$n: invalid repo '$target' (expected <owner>/<repo>, without '.git')" ;;
      *) die 4 "$conf:$n: unknown action '$action' (only 'deps-prefix' and 'test' are supported)" ;;
    esac
    target_lc="$(printf '%s' "$target" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
    for ((i = 0; i < ${#seen_targets[@]}; i++)); do
      if [ "${seen_targets[$i]}" = "$action $target_lc" ]; then
        die 4 "$conf:$n: duplicate $action for $target (line ${seen_lines[$i]})"
      fi
    done
    seen_targets+=("$action $target_lc")
    seen_lines+=("$n")
    case "$action $target_lc" in
      "deps-prefix ${repo_lc%/*}")
        # shellcheck disable=SC2034 # read by callers
        deps_prefix="$cmd" ;;
      "test $repo_lc")
        # shellcheck disable=SC2034 # read by test.sh
        conf_test_cmd="$cmd" ;;
    esac
  done < "$conf"
}

# Checks that $pm is in PATH (exit 3) and resolves $deps_prefix via type -P (exit 3). Sets $prefix_bin.
require_runner_deps() {
  command -v "$pm" >/dev/null || die 3 "missing dependency: $pm"
  # shellcheck disable=SC2034 # read by callers
  prefix_bin=""
  if [ -n "${deps_prefix:-}" ]; then
    prefix_bin="$(type -P "$deps_prefix" || true)"
    case "$prefix_bin" in
      /*) ;;
      *) die 3 "deps-prefix $deps_prefix is not an executable in PATH (shell functions and aliases do not count)" ;;
    esac
  fi
}

_rwd_cmd_pid=""
_rwd_watch_pid=""
_rwd_marker=""

_cleanup_rwd() {
  if [ -n "${_rwd_cmd_pid:-}" ]; then
    kill -TERM -- -"$_rwd_cmd_pid" 2>/dev/null || true
    kill -KILL -- -"$_rwd_cmd_pid" 2>/dev/null || true
  fi
  if [ -n "${_rwd_watch_pid:-}" ]; then
    kill -TERM -- -"$_rwd_watch_pid" 2>/dev/null || true
  fi
  [ -z "${_rwd_marker:-}" ] || rm -f "$_rwd_marker"
}

# Globals: run_deadline (SECONDS value; 0 = no limit), set by the caller as
#   run_deadline=0; [ "$timeout_s" = 0 ] || run_deadline=$((SECONDS + timeout_s))
# run_with_deadline <log_file> <cmd> [args...]
#   Runs (cd "$pr_code_dir" && "$@" >> "$log_file" 2>&1 </dev/null) in its own process group.
#   Returns the command's exit code, or 124 if the deadline hit (and sets run_timed_out=1; else run_timed_out=0).
#   If the deadline already passed, it does not start the command: returns 124 with run_timed_out=1.
run_with_deadline() {
  local log_file="$1"
  shift
  # shellcheck disable=SC2034 # read by callers
  run_timed_out=0
  local deadline="${run_deadline:-0}"
  if [ "$deadline" -ne 0 ] && [ "$SECONDS" -ge "$deadline" ]; then
    # shellcheck disable=SC2034 # read by callers
    run_timed_out=1
    return 124
  fi

  local prev_traps had_m=0 rc=0 parent_pid="$$"
  prev_traps="$(trap -p INT TERM HUP)"
  _rwd_cmd_pid=""
  _rwd_watch_pid=""
  _rwd_marker=""

  if [ "$deadline" -ne 0 ]; then
    _rwd_marker="$(mktemp "${TMPDIR:-/tmp}/th-timeout.XXXXXX")" || die 1 "cannot create temporary file"
  fi

  trap '_cleanup_rwd; exit 130' INT
  trap '_cleanup_rwd; exit 143' TERM
  trap '_cleanup_rwd; exit 129' HUP

  case $- in *m*) had_m=1 ;; esac
  set -m
  (cd "$pr_code_dir" && "$@" >> "$log_file" 2>&1 </dev/null) &
  _rwd_cmd_pid=$!
  (
    while true; do
      sleep 1
      if ! kill -0 "$parent_pid" 2>/dev/null; then
        [ -z "$_rwd_marker" ] || rm -f "$_rwd_marker"
        kill -TERM -- -"$_rwd_cmd_pid" 2>/dev/null || true
        sleep 2
        kill -KILL -- -"$_rwd_cmd_pid" 2>/dev/null || true
        exit 0
      fi
      if [ "$deadline" -ne 0 ] && [ "$SECONDS" -ge "$deadline" ]; then
        printf '1\n' > "$_rwd_marker"
        kill -TERM -- -"$_rwd_cmd_pid" 2>/dev/null || true
        sleep 2
        kill -KILL -- -"$_rwd_cmd_pid" 2>/dev/null || true
        exit 0
      fi
    done
  ) >/dev/null 2>&1 </dev/null &
  _rwd_watch_pid=$!
  [ "$had_m" = 1 ] || set +m

  wait "$_rwd_cmd_pid" 2>/dev/null || rc=$?
  if [ -n "$_rwd_marker" ] && [ -s "$_rwd_marker" ] && kill -0 -- -"$_rwd_cmd_pid" 2>/dev/null; then
    wait "$_rwd_watch_pid" 2>/dev/null || true
  else
    kill -TERM -- -"$_rwd_watch_pid" 2>/dev/null || true
    wait "$_rwd_watch_pid" 2>/dev/null || true
  fi
  _rwd_cmd_pid=""
  _rwd_watch_pid=""

  if [ -n "$_rwd_marker" ] && [ -s "$_rwd_marker" ]; then
    # shellcheck disable=SC2034 # read by callers
    run_timed_out=1
    rc=124
  fi
  [ -z "$_rwd_marker" ] || rm -f "$_rwd_marker"
  _rwd_marker=""

  trap - INT TERM HUP
  [ -z "$prev_traps" ] || eval "$prev_traps"
  return "$rc"
}

# Returns 0 if any dependency manifest or lockfile has local changes (or git fails).
deps_files_dirty() {
  local status
  status="$(git --no-optional-locks -C "$pr_code_dir" status --porcelain --untracked-files=all -- \
    pnpm-lock.yaml package-lock.json .npmrc pnpm-workspace.yaml ':(glob)**/package.json' 2>/dev/null)" || return 0
  [ -n "$status" ]
}

# Returns 0 if node_modules/.th-review-install records the current HEAD and dependency files are clean.
deps_installed() {
  local mark="$pr_code_dir/node_modules/.th-review-install" head_sha marked
  [ -f "$mark" ] || return 1
  head_sha="$(git --no-optional-locks -C "$pr_code_dir" rev-parse HEAD 2>/dev/null)" || return 1
  [ -n "$head_sha" ] || return 1
  marked="$(cat "$mark" 2>/dev/null)" || return 1
  [ "$marked" = "$head_sha" ] || return 1
  ! deps_files_dirty
}

# Truncates log $1, installs dependencies in $pr_code_dir with optional $prefix_bin, and sets $install_bytes.
# If caller sets skip_install=1, skips installing and leaves install_bytes=0.
# On failure or timeout, prints the last 20 log lines to stderr and exits 1.
install_deps() {
  local log_file="$1" install_cmd install_rc=0 run_timed_out=0
  local mark="$pr_code_dir/node_modules/.th-review-install" pre_changed post_changed
  { : > "$log_file"; } 2>/dev/null || die 1 "cannot write $log_file"
  if [ "${skip_install:-0}" = 1 ]; then
    echo "th-review: skipping install (dependencies unchanged)" >&2
    # shellcheck disable=SC2034 # read by callers
    install_bytes=0
    return 0
  fi
  rm -f "$mark"
  pre_changed="$(code_changed_paths)" || exit $?
  install_cmd="${deps_prefix:+$deps_prefix }$pm ${sub[*]}"
  echo "th-review: installing dependencies ($install_cmd)" >&2
  run_with_deadline "$log_file" ${prefix_bin:+"$prefix_bin"} "$pm" "${sub[@]}" || install_rc=$?
  if [ "$run_timed_out" = 1 ]; then
    tail -n 20 "$log_file" >&2 || true
    die 1 "$pm install timed out after ${timeout_s:-0}s; see $log_file"
  fi
  if [ "$install_rc" -ne 0 ]; then
    tail -n 20 "$log_file" >&2 || true
    die 1 "$pm install failed (exit $install_rc); see $log_file"
  fi
  # shellcheck disable=SC2034 # read by callers
  install_bytes="$(wc -c < "$log_file" | tr -d '[:space:]')"
  post_changed="$(code_changed_paths)" || exit $?
  # with changes in code/, restore would undo sources the install built from or files it created
  if [ -d "$pr_code_dir/node_modules" ] && [ -z "$pre_changed$post_changed" ]; then
    { git -C "$pr_code_dir" rev-parse HEAD > "$mark"; } 2>/dev/null || true
  fi
}

# Warns on stderr if $pr_code_dir has changed/untracked files left behind by <what> ($1).
warn_new_files() {
  local what="$1" changed p list="" rc=0
  changed="$(code_changed_paths)" || rc=$?
  [ "$rc" = 0 ] || exit "$rc"
  [ -n "$changed" ] || return 0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    list="${list:+$list, }$p"
  done <<<"$changed"
  [ -z "$list" ] || echo "th-review: warning: $what left new files in code/: $list" >&2
}
