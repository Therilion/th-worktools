# shellcheck shell=bash
# shellcheck disable=SC2154 # $root is set by resolve_root in lib.sh

# One awk pass over all the files (no ENDFILE or other gawk extensions: it must run on one-true-awk and mawk).
# Runs with LC_ALL=C, so length() counts bytes. Prints one TSV row per file: path, lines, tokens, title, summary (up to 3 whole paragraphs separated by \037; jq joins and cuts them).
# Entries are created in BEGIN from ARGV because awk never reads a line of an empty file.
# shortcut: tokens count 1 extra byte when the last line has no newline; a file name with a newline is split in two by the line-by-line read of find's output (names with other control characters are skipped, with a warning); a `---` on line 1 with no closing one swallows the whole file as front matter. Upgrade when one shows up in a real repo.
# An unreadable .md is left out of the index (awk warns on stderr) instead of aborting it.
CTX_AWK=""
IFS= read -r -d '' CTX_AWK <<'AWK' || true
BEGIN {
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
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function unquote(s,  n, a, b) {
  n = length(s)
  if (n >= 2) {
    a = substr(s, 1, 1); b = substr(s, n, 1)
    if ((a == "\"" && b == "\"") || (a == "'" && b == "'")) s = substr(s, 2, n - 2)
  }
  return s
}
FNR == 1 { cur = idx[FILENAME]; fm = 0; fence = 0; cmt = 0; para = 0; np = 0 }
{
  cur = idx[FILENAME]
  nlines[cur] = FNR
  bytes[cur] += length($0) + 1
  line = $0
  sub(/\r$/, "", line)
  if (FNR == 1 && line ~ /^---[ \t]*$/) { fm = 1; next }
  if (fm) {
    if (line ~ /^(---|\.\.\.)[ \t]*$/) fm = 0
    else if (line ~ /^title:/) {
      v = unquote(trim(substr(line, 7)))
      if (v != "") ftitle[cur] = v
    }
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
    s = summ[i]
    gsub(/[\t\r]/, " ", t); gsub(/[\t\r]/, " ", s)
    sub(/^\.\//, "", p)
    printf "%s\t%d\t%d\t%s\t%s\n", p, nlines[i], int(bytes[i] / 4 + 0.5), t, s
  }
}
AWK

# The JSON docs array, built from the TSV rows on stdin. Joining and truncation are here (not in awk) because jq counts characters, not bytes.
# summary: the next paragraph (at most 3 in all) is joined with " · " while the text is under 100 characters; then it is cut to 160.
# Control characters (C0, DEL and C1: ESC, U+009B and the like in third-party docs) become spaces so they never reach a terminal.
# shellcheck disable=SC2016 # $p is a jq variable
CTX_JQ_DEF='def clean: gsub("[\\x00-\\x1f\\x7f\\x{80}-\\x{9f}]"; " ");
  def summary: split("\u001f") | reduce .[] as $p (""; if . == "" then $p elif length < 100 then . + " · " + $p else . end);'
CTX_JQ_DOCS='[inputs | split("\t") | {path: .[0], title: (.[3] | clean),
  summary: (.[4] | summary | clean | if length > 160 then .[0:160] + "…" else . end),
  lines: (.[1] | tonumber), tokens: (.[2] | tonumber)}]'

# The text rows, shared by the output and by the cost estimate so the two cannot drift apart.
# shellcheck disable=SC2016 # no shell expansion inside the jq program
CTX_JQ_ROW='def row: "\(.path | clean)  ~\(.tokens)  \(.title)" + (if .summary == "" then "" else " — \(.summary)" end);
  def grow: "\(.path | clean)  \(.docs) \(if .docs == 1 then "doc" else "docs" end)  ~\(.tokens)";'
# Budget (plan §6): the cost is the bytes of the text output / 4, rounded up, also for --json. Over budget: the docs directly under the start dir stay as rows
# and each subdirectory becomes one group row. `warn` says why a warning is due: "grouped" (does not fit even grouped) or "flat" (nothing to group).
# shellcheck disable=SC2016 # $path and the like are jq variables
CTX_JQ_GROUP='def cost($d; $g): ([$d[] | row] + [$g[] | grow]) | map(utf8bytelength + 1) | add // 0 | (. + 3) / 4 | floor;
  ($path | if . == "." then "" else . + "/" end) as $pre | ($budget | tonumber) as $b
  | '"$CTX_JQ_DOCS"' as $d
  | def sub: .path | ltrimstr($pre);
  if $b == 0 or cost($d; []) <= $b then {grouped: false, docs: $d, groups: [], warn: ""}
  else
    [$d[] | select(sub | contains("/") | not)] as $direct
    | [$d[] | select(sub | contains("/"))] | group_by(sub | split("/")[0])
    | map({path: ($pre + (.[0] | sub | split("/")[0]) + "/"), docs: length, tokens: (map(.tokens) | add)}) | sort_by(.path) as $g
    | if $g == [] then {grouped: false, docs: $d, groups: [], warn: "flat"}
      else {grouped: true, docs: $direct, groups: $g, warn: (if cost($direct; $g) > $b then "grouped" else "" end)} end
  end | {root: $root, path: $path, budget: $b} + .'

# Name rules shared by every walk: pruned directories (fixed, plus the 'exclude' lines of ctx.conf: see ctx_set_prune), .md/.mdx only, never .env*. No -L anywhere: see ctx_follow_link.
CTX_PRUNE=()
CTX_FILES=( -type f \( -name '*.md' -o -name '*.mdx' \) ! -name '.env*' )
ctx_set_prune() {
  CTX_PRUNE=( \( -type d -o -type l \) \( -name .git -o -name node_modules -o -name .codegraph -o -name vendor -o -name dist
    -o -name build -o -name target -o -name .venv -o -name .next -o -name coverage -o -name .agents -o -name .cursor -o -name .opencode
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

ctx_index() {
  local path="" json=0 budget=4000 start files=() f skipped=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --path) { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--path requires a non-empty value"; case "$2" in --*) bad_usage "--path requires a directory, got option: $2" ;; esac; path="$2"; shift 2 ;;
      --budget)
        [ $# -ge 2 ] || bad_usage "--budget requires a non-negative integer"
        case "$2" in ""|*[!0-9]*) bad_usage "--budget requires a non-negative integer, got: $2" ;; esac
        budget="$2"; shift 2 ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  read_ctx_conf
  ctx_set_prune
  resolve_root
  [ -z "$path" ] || path="$(check_path "$path")"
  : "${path:=.}"
  start="$path"
  [ "$start" = . ] || start="./$start"

  cd "$root" || die 4 "cannot enter the repo root: $root"
  while IFS= read -r f; do
    # names with control characters (ESC, TAB, ...) never reach the output; only their count is reported
    case "$f" in *[[:cntrl:]]*) skipped=$((skipped + 1)) ;; *) files+=("$f") ;; esac
  done < <(ctx_discover "$start" "$([ -z "$(path_symlinks "$path")" ] && echo 0 || echo 1)" | LC_ALL=C sort)
  [ "$skipped" = 0 ] || echo "th-ctx: warning: skipped $skipped file(s) with control characters in the name" >&2

  # shortcut: the file list goes through argv, so a repo with so many docs that it passes ARG_MAX fails; batch with xargs then.
  local res
  res="$(
    {
      if [ "${#files[@]}" -gt 0 ]; then LC_ALL=C awk "$CTX_AWK" "${files[@]}" </dev/null; fi
    } | jq -nRc --arg root "$root" --arg path "$path" --arg budget "$budget" "$CTX_JQ_DEF $CTX_JQ_ROW $CTX_JQ_GROUP"
  )"
  case "$(printf '%s\n' "$res" | jq -r '.warn')" in
    grouped) echo "th-ctx: warning: index exceeds the budget even grouped; narrow it with --path" >&2 ;;
    flat) echo "th-ctx: warning: index exceeds the budget and has no subdirectories to group" >&2 ;;
  esac
  if [ "$json" = 1 ]; then
    printf '%s\n' "$res" | jq 'del(.warn)'
  else
    printf '%s\n' "$res" | jq -r "$CTX_JQ_DEF $CTX_JQ_ROW (.docs[] | row), (.groups[] | grow)"
  fi
}
