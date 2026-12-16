# shellcheck shell=bash
# shellcheck disable=SC2154 # $root is set by resolve_root in lib.sh

# One awk pass over all the files (no ENDFILE or other gawk extensions: it must run on one-true-awk and mawk).
# Runs with LC_ALL=C, so length() counts bytes. Prints one TSV row per file: path, lines, tokens, title, summary (up to 3 whole paragraphs separated by \037; jq joins and cuts them).
# Entries are created in BEGIN from ARGV because awk never reads a line of an empty file.
# stdin carries the --changed patterns, one "<changed file>\t<pattern>" per line (empty without --changed), an optional "\002<key>" ticket key line, and optional "\001<path>" ticket-hit lines.
# The 6th column says whether the doc itself changed (1), the 7th lists the changed files it mentions (\037-separated), and the 8th says whether it matched the ticket (1).
# shortcut: tokens count 1 extra byte when the last line has no newline; a file name with a newline is split in two by the line-by-line read of find's output (names with other control characters are skipped, with a warning); a `---` on line 1 with no closing one swallows the whole file as front matter. Upgrade when one shows up in a real repo.
# An unreadable .md is left out of the index (awk warns on stderr) instead of aborting it.
CTX_AWK=""
IFS= read -r -d '' CTX_AWK <<'AWK' || true
BEGIN {
  while ((getline l < "/dev/stdin") > 0) {
    if (substr(l, 1, 1) == "\001") { isticket[substr(l, 2)] = 1 }
    else if (substr(l, 1, 1) == "\002") { tkey = substr(l, 2) }
    else if (split(l, a, "\t") == 2) { ischanged[a[1]] = 1; if (a[2] != "") { n++; file[n] = a[1]; pat[n] = a[2] } }
  }
  # one alternation per block of 50 patterns, to skip whole blocks on the lines that mention none of them
  for (j = 1; j <= n; j++) { b = int((j + 49) / 50); re[b] = (j % 50 == 1 ? "" : re[b] "|") esc(pat[j]) }
  nre = int((n + 49) / 50)
  # the key is validated (no regex metacharacters); it must not touch a letter or digit on the left nor a digit on the right
  tre = "(^|[^A-Za-z0-9])" tkey "([^0-9]|$)"
  for (i = 1; i < ARGC; i++) {
    f = ARGV[i]
    if ((getline junk < f) < 0) {
      w = f; sub(/^\.\//, "", w)
      print "th-ctx: warning: cannot read " w > "/dev/stderr"
      ARGV[i] = ""
    } else idx[f] = i
    close(f)
  }
}
function esc(s) { gsub(/[]\\^$.|?*+()[{}]/, "\\\\&", s); return s }
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function unquote(s,  n, a, b) {
  n = length(s)
  if (n >= 2) {
    a = substr(s, 1, 1); b = substr(s, n, 1)
    if ((a == "\"" && b == "\"") || (a == "'" && b == "'")) s = substr(s, 2, n - 2)
  }
  return s
}
# True when p occurs in s at the start or after a character that cannot be part of a path, optionally with a relative prefix in between (./, ../ or a leading /),
# so package.json is not found inside packages/web/package.json but ](../package.json) counts.
function cited(s, p,  at, i) {
  while ((i = index(substr(s, at + 1), p)) > 0) {
    at += i
    if (substr(s, 1, at - 1) ~ /(^|[^A-Za-z0-9._\/-])(\/|(\.\.?\/)+)?$/) return 1
  }
  return 0
}
FNR == 1 { cur = idx[FILENAME]; fm = 0; dline = 0; fence = 0; cmt = 0; para = 0; np = 0; self = FILENAME; sub(/^\.\//, "", self) }
{
  cur = idx[FILENAME]
  nlines[cur] = FNR
  bytes[cur] += length($0) + 1
  if (tkey != "" && !(self in isticket) && index($0, tkey) > 0 && $0 ~ tre) isticket[self] = 1
  # shortcut: a line that hits a block is still tried against its 50 patterns, and one-true-awk caches only a few compiled regexes, so thousands of changed files will be slow again; use a real multi-pattern search then.
  for (b = 1; b <= nre; b++) {
    if ($0 !~ re[b]) continue
    for (j = (b - 1) * 50 + 1; j <= b * 50 && j <= n; j++)
      if (file[j] != self && !((cur, file[j]) in seen) && cited($0, pat[j])) { seen[cur, file[j]] = 1; m[cur] = (m[cur] == "" ? "" : m[cur] "\037") file[j] }
  }
  line = $0
  sub(/\r$/, "", line)
  if (FNR == 1 && line ~ /^---[ \t]*$/) { fm = 1; next }
  if (fm) {
    if (line ~ /^(---|\.\.\.)[ \t]*$/) fm = 0
    else if (line ~ /^title:/) {
      v = unquote(trim(substr(line, 7)))
      if (v != "") ftitle[cur] = v
    }
    else if (line ~ /^description:/) {
      # the block scalar check runs before unquote, so a quoted value that starts with > or | is kept
      v = trim(substr(line, 13))
      if (v !~ /^[>|]/) { v = unquote(v); if (v != "") fdesc[cur] = v }
    }
    # a plain description that continues on an indented line would be cut: fall back to the paragraph, as for a block scalar
    else if (dline && line ~ /^[ \t]+[^ \t]/) delete fdesc[cur]
    dline = (line ~ /^description:/)
    next
  }
  line = trim(line)
  while (line ~ /^>/) { sub(/^>/, "", line); line = trim(line) }
  if (fence) { if (length(line) >= flen && match(line, "^[" fch "]+$")) fence = 0; next }
  if (cmt) { if (index(line, "-->")) cmt = 0; next }
  skip = 1
  if (line ~ /^(```|~~~)/) {
    fence = 1; fch = substr(line, 1, 1)
    if (fch == "`") match(line, /^`+/); else match(line, /^~+/)
    flen = RLENGTH
  }
  else if (line ~ /^<!--/) { if (!index(line, "-->")) cmt = 1 }
  else if (line ~ /^#+([ \t]|$)/) {
    if (line ~ /^#[ \t]/ && !(cur in htitle)) {
      h = substr(line, 2); sub(/[ \t]+#+$/, "", h); h = trim(h)
      if (h != "") htitle[cur] = h
    }
  }
  else if (line ~ /^\|/ || line ~ /^!\[/ || line ~ /^\[!\[/) { }
  else skip = 0
  if (skip || line == "") { para = 0; next }
  # a new paragraph is kept only while the summary may still be under 100 characters: 400 bytes are at least 100 characters
  if (para) summ[cur] = summ[cur] " " line
  else if (np < 3 && length(summ[cur]) < 400) { summ[cur] = (np ? summ[cur] "\037" : "") line; np++; para = 1 }
}
END {
  for (i = 1; i < ARGC; i++) {
    p = ARGV[i]
    if (p == "") continue
    t = (i in ftitle) ? ftitle[i] : ((i in htitle && htitle[i] != "") ? htitle[i] : "")
    if (t == "") { t = p; sub(/.*\//, "", t); sub(/\.mdx?$/, "", t) }
    s = (i in fdesc) ? fdesc[i] : summ[i]
    gsub(/[\t\r]/, " ", t); gsub(/[\t\r]/, " ", s)
    sub(/^\.\//, "", p)
    printf "%s\t%d\t%d\t%s\t%s\t%d\t%s\t%d\n", p, nlines[i], int(bytes[i] / 4 + 0.5), t, s, (p in ischanged), m[i], (p in isticket)
  }
}
AWK

# The JSON docs array, built from the TSV rows on stdin. Joining and truncation are here (not in awk) because jq counts characters, not bytes.
# summary: the next paragraph (at most 3 in all) is joined with " · " while the text is under 100 characters; then it is cut to 160.
# Control characters (C0, DEL and C1: ESC, U+009B and the like in third-party docs) become spaces so they never reach a terminal.
# shellcheck disable=SC2016 # $p is a jq variable
CTX_JQ_DEF='def clean: gsub("[\\x00-\\x1f\\x7f\\x{80}-\\x{9f}]"; " ");
  def summary: split("\u001f") | reduce .[] as $p (""; if . == "" then $p elif length < 100 then . + " · " + $p else . end);'
# shellcheck disable=SC2016 # no shell expansion inside the jq program
CTX_JQ_DOC='def doc: {path: .[0], title: (.[3] | clean),
  summary: (.[4] | summary | clean | if length > 160 then .[0:160] + "…" else . end),
  lines: (.[1] | tonumber), tokens: (.[2] | tonumber)};'

# The text rows, shared by the output and by the cost estimate so the two cannot drift apart.
# shellcheck disable=SC2016 # no shell expansion inside the jq program
CTX_JQ_ROW='def refs: if has("matches") | not then "" else (.matches | length) as $n
    | "\(if .changed then "*" else " " end)\(if $ticket == "" then "" elif .ticket then "T" else " " end) \($n) \(if $n == 1 then "ref " else "refs" end)  " end;
  def row: "\(.path | clean)  ~\(.tokens)  \(refs)\(.title)" + (if .summary == "" then "" else " — \(.summary)" end);
  def grow: "\(.path | clean)  \(.docs) \(if .docs == 1 then "doc" else "docs" end)  ~\(.tokens)";'
# Budget (plan §6): the cost is the bytes of the text output / 4, rounded up, also for --json. Over budget: the docs directly under the start dir stay as rows
# and each subdirectory becomes one group row. `warn` says why a warning is due: "grouped" (does not fit even grouped) or "flat" (nothing to group).
# shellcheck disable=SC2016 # $path and the like are jq variables
CTX_JQ_GROUP="$CTX_JQ_DOC"'def cost($d; $g): ([$d[] | row] + [$g[] | grow]) | map(utf8bytelength + 1) | add // 0 | (. + 3) / 4 | floor;
  ($path | if . == "." then "" else . + "/" end) as $pre | ($budget | tonumber) as $b
  | [inputs | split("\t") | doc] as $d
  | def sub: .path | ltrimstr($pre);
  if $b == 0 or cost($d; []) <= $b then {grouped: false, docs: $d, groups: [], warn: ""}
  else
    [$d[] | select(sub | contains("/") | not)] as $direct
    # from the root, a declared docs dir (absolute paths) is one group of its own; the longest one wins, since a nested symlinked one is walked on its own
    | def key: if $path == "." and (.path | startswith("/")) then .path as $p | [$sources[] | select(.docs > 0) | .dir + "/" | select(. as $s | $p | startswith($s))] | max_by(length)
        else $pre + (sub | split("/")[0]) + "/" end;
    [$d[] | select(sub | contains("/"))] | group_by(key)
    | map({path: (.[0] | key), docs: length, tokens: (map(.tokens) | add)}) | sort_by(.path) as $g
    | if $g == [] then {grouped: false, docs: $d, groups: [], warn: "flat"}
      else {grouped: true, docs: $direct, groups: $g, warn: (if cost($direct; $g) > $b then "grouped" else "" end)} end
  end | {root: $root, path: $path, budget: $b} + . + {sources: $sources}'

# --changed (plan §7): only the docs related to the changes, never grouped; over budget the end of the sorted list is cut ($n rows fit, same cost as above).
# shellcheck disable=SC2016 # $path and the like are jq variables
CTX_JQ_CHANGED="$CTX_JQ_DOC"'($budget | tonumber) as $b
  | [inputs | split("\t") | doc + {changed: (.[5] == "1"), ticket: (.[7] == "1"), matches: (.[6] // "" | split("\u001f") | map(clean) | sort)} | select(.changed or .ticket or .matches != [])]
  | sort_by([(.changed | not), (.ticket | not), -(.matches | length), .path]) as $d
  | (reduce ($d[] | row | utf8bytelength + 1) as $x ({bytes: 0, n: 0};
      .bytes += $x | if $b == 0 or ((.bytes + 3) / 4 | floor) <= $b then .n += 1 else . end) | .n) as $n
  | (($d | length) - $n) as $o
  | {root: $root, path: $path, budget: $b, grouped: false, docs: $d[:$n], groups: [], base: $base, ticket: (if $ticket == "" then null else $ticket end), omitted: $o, sources: $sources,
     warn: (if $o > 0 then "omitted \($o)" elif $d == [] then "none" else "" end)}'

# Name rules shared by every walk: pruned directories (fixed, plus the 'exclude' lines of ctx.conf: see ctx_set_prune), .md/.mdx only, never .env*. No -L anywhere: see ctx_follow_link.
CTX_PRUNE=()
CTX_FILES=( -type f \( -name '*.md' -o -name '*.mdx' \) ! -name '.env*' )
ctx_set_prune() {
  CTX_PRUNE=( \( -type d -o -type l \) \( -name .git -o -name node_modules -o -name .codegraph -o -name vendor -o -name dist
    -o -name build -o -name target -o -name .venv -o -name .next -o -name coverage -o -name .agents -o -name .cursor -o -name .opencode
    -o -path '*/.claude/skills' -o -path '*/.claude/commands' -o -path '*/.claude/agents' -o -path '*/.claude/worktrees'
    -o -path '*/.gemini/skills' -o -path '*/.gemini/commands' -o -path '*/.gemini/agents'
    -o -path '*/.agent/skills' -o -path '*/.agent/workflows'
    ${CTX_EXCLUDE[@]+"${CTX_EXCLUDE[@]}"} \) -prune -o )
}

# Follows the untracked-or-not symlink $1 found in the walk; the decision itself is link_verdict (lib.sh), the same one --path uses.
# Nested symlinks (inside a followed link) are never followed: -H follows only the link itself, and the walk below it prints regular files only.
ctx_follow_link() {
  local l="$1"
  if [ ! -d "$l" ]; then
    # not a directory: the name rule comes first, so a link to hosts.txt never warns
    case "${l##*/}" in .env*) return 0 ;; *.md|*.mdx) ;; *) return 0 ;; esac
    [ -f "$l" ] || return 0
  fi
  if ! link_verdict "$l"; then
    if [ "$link_why" = target ]; then
      l="${l#./}"
      echo "th-ctx: warning: not following ${l//[[:cntrl:]]/ }: its target must be inside \$HOME and must not contain the repo" >&2
    fi
    return 0
  fi
  if [ -d "$l" ]; then
    # \001 is never the first byte of a found path; ctx_collect records the link path (when free of control chars) and canonical target
    case "${l#./}" in
      *[[:cntrl:]]*) printf '\001\t%s\n' "$link_dest" ;;
      *) printf '\001%s\t%s\n' "${l#./}" "$link_dest" ;;
    esac
    { find -H "$l" -maxdepth 8 -mindepth 1 "${CTX_PRUNE[@]}" "${CTX_FILES[@]}" -print || true; }
  else
    printf '%s\n' "$l"
  fi
  return 0
}

# Prints the docs under $1 (physical walk). $2=1 when $1 itself goes through a symlink: then the symlinks found are not followed.
# shortcut: one git process per symlink found; batch them if a repo ever has hundreds. find's non-zero exit (permission errors) is tolerated.
ctx_discover() {
  local p
  { find -H "$1" -maxdepth 8 -mindepth 1 "${CTX_PRUNE[@]}" \( \( "${CTX_FILES[@]}" \) -o -type l \) -print || true; } | while IFS= read -r p; do
    if [ ! -L "$p" ]; then printf '%s\n' "$p"
    elif [ "$2" = 0 ]; then ctx_follow_link "$p"
    fi
  done
}

# Prints the docs found by walking $2 from inside $1, with that leading $2 replaced by $3: inside a declared docs dir, so 'exclude a/b' prunes <dir>/a/b. Symlinks are not followed.
ctx_walk_docs() {
  local f
  (cd "$1" 2>/dev/null && ctx_discover "$2" 1) | while IFS= read -r f; do printf '%s\n' "$3${f#"$2"}"; done
}

# True when declared docs dir number $1 is, canonically, the same as or inside the repo root, a followed symlink's target ($followed) or another declared dir:
# that walk already lists its docs. resolve_docs dropped exact repeats, so the outer of two nested declared dirs is always the one walked.
# shortcut: a followed symlink whose target is inside a declared dir still lists those docs twice; prune that subtree if it shows up in a real setup.
ctx_docs_covered() {
  local c="${DOCS_CANON[$1]}/" x j=0
  case "$c" in "$root"/*) return 0 ;; esac
  while IFS= read -r x; do
    [ -z "$x" ] || case "$c" in "$x"/*) return 0 ;; esac
  done <<<"$followed"
  while [ "$j" -lt "${#DOCS_CANON[@]}" ]; do
    [ "$j" = "$1" ] || case "$c" in "${DOCS_CANON[$j]}"/*) return 0 ;; esac
    j=$((j + 1))
  done
  return 1
}

# Appends the paths on stdin to $files, the followed link targets to $followed and "<link>\t<canon>" pairs to $followed_links.
ctx_collect() {
  local f
  while IFS= read -r f; do
    # names with control characters (ESC, TAB, ...) never reach the output; only their count is reported
    case "$f" in
      $'\001'*)
        f="${f#?}"
        [ -z "${f%%$'\t'*}" ] || followed_links+=("$f")
        followed="$followed${f#*$'\t'}"$'\n'
        ;;
      *[[:cntrl:]]*) skipped=$((skipped + 1)) ;;
      *) files+=("$f") ;;
    esac
  done
}

# Prints "\001<prefix>/<file>" (no slash when $2 is empty) for files touched by commits in $1 whose message contains the ticket key $3 (same boundary rule as the content search). $4: optional extra git log flag.
# Tolerates git errors (broken, empty or shallow repo) without aborting or printing to stderr.
ctx_git_ticket_log() {
  local dir="$1" prefix="$2" key="$3" f
  { git --no-pager -C "$dir" log -z --diff-merges=first-parent --no-show-signature ${4:+"$4"} --relative -E --grep="(^|[^A-Za-z0-9])$key([^0-9]|\$)" --name-only --format= 2>/dev/null || true; } | while IFS= read -r -d '' f; do
    [ -n "$f" ] || continue
    case "$f" in *[[:cntrl:]]*) continue ;; esac
    printf '\001%s%s\n' "${prefix:+$prefix/}" "$f"
  done
}

# Prints "\001<indexed path>" lines for docs matching the ticket key $1 in git history.
ctx_ticket_hits() {
  local key="$1" e link_rel link_canon i=0
  for e in "${followed_links[@]+"${followed_links[@]}"}"; do
    link_rel="${e%%$'\t'*}"
    link_canon="${e#*$'\t'}"
    ctx_git_ticket_log "$link_canon" "$link_rel" "$key"
  done
  if [ -n "$abs_dir" ]; then
    ctx_git_ticket_log "$abs_canon/$abs_sub" "$path" "$key"
  else
    # no merges here: syncing main into the branch would mark every doc main brought
    ctx_git_ticket_log "$root" "" "$key" --no-merges
    while [ "$walk_docs" = 1 ] && [ "$i" -lt "${#DOCS_DIR[@]}" ]; do
      ctx_docs_covered "$i" || ctx_git_ticket_log "${DOCS_CANON[$i]}" "${DOCS_DIR[$i]}" "$key"
      i=$((i + 1))
    done
  fi
}

ctx_index() {
  local path="" json=0 budget=4000 start files=() skipped=0 followed="" followed_links=() sources="" i n abs_dir="" abs_canon="" abs_sub="" path_link="" link_t="" walk_docs=0 changed=0 base="" base_arg="" patterns="" ticket="" ticket_arg="" ticket_hits="" prog="$CTX_JQ_GROUP"
  while [ $# -gt 0 ]; do
    case "$1" in
      --path) { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--path requires a non-empty value"; case "$2" in --*) bad_usage "--path requires a directory, got option: $2" ;; esac; path="$2"; shift 2 ;;
      --budget)
        [ $# -ge 2 ] || bad_usage "--budget requires a non-negative integer"
        case "$2" in ""|*[!0-9]*) bad_usage "--budget requires a non-negative integer, got: $2" ;; esac
        budget="$2"; shift 2 ;;
      --changed) changed=1; shift ;;
      --base) { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--base requires a branch name"; case "$2" in -*) bad_usage "--base requires a branch name, got option: $2" ;; esac; base_arg="$2"; shift 2 ;;
      --ticket)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--ticket requires a key"
        case "$2" in -*) bad_usage "--ticket requires a key, got option: $2" ;; esac
        valid_ticket_key "$2" || bad_usage "--ticket requires a key like ABC-123, got: $2"
        ticket_arg="$2"; shift 2 ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  { [ -z "$base_arg" ] || [ "$changed" = 1 ]; } || bad_usage "--base requires --changed"
  { [ -z "$ticket_arg" ] || [ "$changed" = 1 ]; } || bad_usage "--ticket requires --changed"

  read_ctx_conf
  ctx_set_prune
  resolve_root
  resolve_docs
  case "$path" in
    "") path=. walk_docs=1 ;;
    /*) check_abs_path "$path" ;;
    *) path="$(check_path "$path")"; path_link="$(path_symlinks "$path")" ;;
  esac
  start="$path"
  [ "$start" = . ] || start="./$start"

  cd "$root" || die 4 "cannot enter the repo root: $root"
  if [ "$changed" = 1 ]; then
    prog="$CTX_JQ_CHANGED"
    resolve_base "$base_arg"
    patterns="$(ctx_patterns "$base")"
    resolve_ticket "$ticket_arg"
  fi
  if [ -n "$abs_dir" ]; then
    ctx_collect < <(ctx_walk_docs "$abs_canon" "$abs_sub" "$path" | LC_ALL=C sort)
    sources="$abs_dir"$'\t'"${#files[@]}"$'\n'
  else
    # check_path already validated the link; only the ticket history (set with --changed) needs its target
    if [ -n "$ticket" ] && [ -n "$path_link" ]; then
      case "$path_link" in *[[:cntrl:]]*) ;; *)
        if link_t="$(link_target "$root/$path_link")"; then followed_links+=("$path_link"$'\t'"$link_t"); fi ;;
      esac
    fi
    ctx_collect < <(ctx_discover "$start" "$([ -z "$path_link" ] && echo 0 || echo 1)" | LC_ALL=C sort)
    # the declared docs dirs, only without --path; one another walk already covers counts 0
    i=0
    while [ "$walk_docs" = 1 ] && [ "$i" -lt "${#DOCS_DIR[@]}" ]; do
      n="${#files[@]}"
      ctx_docs_covered "$i" || ctx_collect < <(ctx_walk_docs "${DOCS_DIR[$i]}" . "${DOCS_DIR[$i]}" | LC_ALL=C sort)
      sources="$sources${DOCS_DIR[$i]}"$'\t'"$((${#files[@]} - n))"$'\n'
      i=$((i + 1))
    done
  fi
  [ "$skipped" = 0 ] || echo "th-ctx: warning: skipped $skipped file(s) with control characters in the name" >&2

  if [ "$changed" = 1 ] && [ -n "$ticket" ] && [ "${#files[@]}" -gt 0 ]; then
    ticket_hits="$(ctx_ticket_hits "$ticket")"
  fi

  # shortcut: the file list goes through argv, so a repo with so many docs that it passes ARG_MAX fails; batch with xargs then.
  local res
  # shortcut: sources count the files handed to awk, so an unreadable doc still counts; count awk's rows per dir if that ever matters
  sources="$(printf '%s' "$sources" | jq -Rnc '[inputs | split("\t") | {dir: .[0], docs: (.[1] | tonumber)}]')"
  res="$(
    {
      if [ "${#files[@]}" -gt 0 ]; then
        LC_ALL=C awk "$CTX_AWK" "${files[@]}" < <(
          printf '%s\n' "$patterns"
          [ -z "$ticket" ] || printf '\002%s\n' "$ticket"
          [ -z "$ticket_hits" ] || printf '%s\n' "$ticket_hits"
        )
      fi
    } | jq -nRc --arg root "$root" --arg path "$path" --arg budget "$budget" --arg base "$base" --arg ticket "$ticket" --argjson sources "$sources" "$CTX_JQ_DEF $CTX_JQ_ROW $prog"
  )"
  local warn
  warn="$(printf '%s\n' "$res" | jq -r '.warn')"
  case "$warn" in
    "omitted "*) echo "th-ctx: warning: ${warn#omitted } more docs omitted; narrow it with --path" >&2 ;;
    grouped) echo "th-ctx: warning: index exceeds the budget even grouped; narrow it with --path" >&2 ;;
    none) [ "$json" = 1 ] || echo "th-ctx: no docs related to the changes against $base" >&2 ;;
    flat) echo "th-ctx: warning: index exceeds the budget and has no subdirectories to group" >&2 ;;
  esac
  if [ "$json" = 1 ]; then
    printf '%s\n' "$res" | jq 'del(.warn)'
  else
    printf '%s\n' "$res" | jq -r --arg ticket "$ticket" "$CTX_JQ_DEF $CTX_JQ_ROW (.docs[] | row), (.groups[] | grow)"
  fi
}
