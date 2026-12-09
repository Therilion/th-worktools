# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree

# Sets $pm and $sub (the install command) from the lockfile in worktree $1; $pm stays empty if there is none.
detect_pm() {
  pm=""
  if [ -f "$1/pnpm-lock.yaml" ]; then
    pm=pnpm
    sub=(install --frozen-lockfile)
  elif [ -f "$1/package-lock.json" ]; then
    pm=npm
    sub=(ci)
  fi
}

# Reads optional review.conf, validating every line and setting $deps_prefix when an entry matches $repo's owner.
read_review_conf() {
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/review.conf"
  local line action owner cmd extra owner_lc repo_owner_lc n=0 i
  local seen_owners=() seen_lines=()
  deps_prefix=""
  { [ -e "$conf" ] || [ -L "$conf" ]; } || return 0
  { [ -f "$conf" ] && [ -r "$conf" ]; } || die 4 "cannot read $conf"
  repo_owner_lc="$(printf '%s' "${repo%/*}" | LC_ALL=C tr '[:upper:]' '[:lower:]')"

  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    action="" owner="" cmd="" extra=""
    read -r action owner cmd extra <<<"$line" || true
    case "$action" in
      ""|"#"*) continue ;;
      deps-prefix) ;;
      *) die 4 "$conf:$n: unknown action '$action' (only 'deps-prefix' is supported)" ;;
    esac
    { [ -n "$owner" ] && [ -n "$cmd" ] && [ -z "$extra" ]; } || die 4 "$conf:$n: expected 'deps-prefix <owner> <command>'"
    case "$cmd" in
      */*) die 4 "$conf:$n: deps-prefix must be a command name in PATH, without '/': $cmd" ;;
    esac
    owner_lc="$(printf '%s' "$owner" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
    for ((i = 0; i < ${#seen_owners[@]}; i++)); do
      if [ "${seen_owners[$i]}" = "$owner_lc" ]; then
        die 4 "$conf:$n: duplicate deps-prefix for $owner (line ${seen_lines[$i]})"
      fi
    done
    seen_owners+=("$owner_lc")
    seen_lines+=("$n")
    if [ "$owner_lc" = "$repo_owner_lc" ]; then
      deps_prefix="$cmd"
    fi
  done < "$conf"
}

# Emits failure marker lines (cap 50) and, when test_rc != 0, the last 20 lines of the test portion of $1 (from byte $2+1).
emit_failures() {
  local log_file="$1" install_bytes="$2" test_rc="$3"
  local offset=$((install_bytes + 1))
  tail -c +"$offset" "$log_file" | LC_ALL=C grep -a -F -e FAIL -e '✗' -e '×' -e '●' -e 'not ok' -e 'Error:' | head -n 50 || true
  if [ "$test_rc" -ne 0 ]; then
    tail -c +"$offset" "$log_file" | tail -n 20 || true
  fi
}

review_test() {
  local yes=0 json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --yes) yes=1; shift ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  command -v gh >/dev/null || die 3 "missing dependency: gh"
  resolve_pr_worktree

  local gh_out="" is_cross
  run_gh_capture "gh pr view failed" gh pr view "$pr_num" --repo "$repo" --json isCrossRepository
  printf '%s' "$gh_out" | jq -e 'type == "object" and (.isCrossRepository | type == "boolean")' >/dev/null 2>&1 || die 4 "unexpected output from gh pr view"
  is_cross="$(printf '%s' "$gh_out" | jq -r '.isCrossRepository')"
  [ "$is_cross" != "true" ] || die 4 "refusing to run code from a fork"

  local deps_prefix=""
  read_review_conf

  local pm="" sub=()
  detect_pm "$pr_code_dir"
  [ -n "$pm" ] || die 4 "no supported lockfile (pnpm-lock.yaml or package-lock.json)"

  { [ -f "$pr_code_dir/package.json" ] && [ -r "$pr_code_dir/package.json" ] && jq -e 'type == "object" and (.scripts | type == "object") and (.scripts.test | type == "string" and length > 0)' "$pr_code_dir/package.json" >/dev/null 2>&1; } || die 4 "no test script in package.json"

  command -v "$pm" >/dev/null || die 3 "missing dependency: $pm"

  local prefix_bin=""
  if [ -n "$deps_prefix" ]; then
    prefix_bin="$(type -P "$deps_prefix" || true)"
    case "$prefix_bin" in
      /*) ;;
      *) die 3 "deps-prefix $deps_prefix is not an executable in PATH (shell functions and aliases do not count)" ;;
    esac
  fi

  local log_file="$pr_dir/tests.log"
  local install_cmd="${deps_prefix:+$deps_prefix }$pm ${sub[*]}"
  local test_cmd="$pm test"

  if [ "$yes" = 0 ]; then
    if [ "$json" = 1 ]; then
      jq -n \
        --arg install "$install_cmd" \
        --arg test "$test_cmd" \
        --arg log "$log_file" \
        '{dry_run: true, install: $install, test: $test, log: $log}'
    else
      {
        echo "th-review: dry-run (pass --yes to run the PR's code)"
        echo "  install: $install_cmd"
        echo "  test:    $test_cmd"
        echo "  log:     $log_file"
      } >&2
    fi
    return 0
  fi

  local install_rc=0 install_bytes test_start test_rc=0 seconds
  { : > "$log_file"; } 2>/dev/null || die 1 "cannot write $log_file"
  echo "th-review: installing dependencies ($install_cmd)" >&2
  (cd "$pr_code_dir" && ${prefix_bin:+"$prefix_bin"} "$pm" "${sub[@]}" >> "$log_file" 2>&1 </dev/null) || install_rc=$?
  if [ "$install_rc" -ne 0 ]; then
    tail -n 20 "$log_file" >&2 || true
    die 1 "$pm install failed (exit $install_rc); see $log_file"
  fi
  install_bytes="$(wc -c < "$log_file" | tr -d '[:space:]')"

  echo "th-review: running tests ($test_cmd)" >&2
  test_start="$SECONDS"
  (cd "$pr_code_dir" && "$pm" test >> "$log_file" 2>&1 </dev/null) || test_rc=$?
  seconds=$((SECONDS - test_start))

  if [ "$json" = 1 ]; then
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -R . | jq -s --argjson exit "$test_rc" --argjson seconds "$seconds" --arg log "$log_file" \
      '{exit: $exit, seconds: $seconds, log: $log, failures: .}'
  else
    echo "th-review: tests exited $test_rc in ${seconds}s; log: $log_file" >&2
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -Rr '"  \(.)"' >&2
  fi
}
