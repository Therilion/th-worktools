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
# Prints the tests' part of log $2 (from byte $1) without ANSI codes (nx forces color on runners) or blank lines.
test_output() {
  local esc
  esc="$(printf '\033')"
  tail -c +"$1" "$2" | LC_ALL=C sed -e "s/$esc\[[0-9;?]*[A-Za-z]//g" -e '/^[[:space:]]*$/d'
}

emit_failures() {
  local log_file="$1" install_bytes="$2" test_rc="$3"
  local offset=$((install_bytes + 1))
  test_output "$offset" "$log_file" | LC_ALL=C grep -a -F -e FAIL -e '✗' -e '✖' -e '×' -e '●' -e 'not ok' -e 'Error:' | head -n 50 || true
  if [ "$test_rc" -ne 0 ]; then
    test_output "$offset" "$log_file" | tail -n 20 || true
  fi
}

# Returns 0 if $1/package.json defines a non-empty string .scripts[$2].
has_pkg_script() {
  local pkg="$1/package.json" name="$2"
  [ -f "$pkg" ] && [ -r "$pkg" ] && jq -e --arg s "$name" \
    'type == "object" and (.scripts | type == "object") and (.scripts[$s] | type == "string" and length > 0)' \
    "$pkg" >/dev/null 2>&1
}

review_test() {
  local base_arg="" script_arg="" yes=0 json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --base)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--base requires a branch name"
        case "$2" in -*) bad_usage "--base requires a branch name, got option: $2" ;; esac
        base_arg="$2"
        shift 2 ;;
      --script)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--script requires a script name"
        case "$2" in -*) bad_usage "invalid script name: $2" ;; esac
        script_arg="$2"
        shift 2 ;;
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

  # shellcheck disable=SC2034 # base and base_name are set by resolve_base
  local base="" base_name="" base_sha=""
  if [ -n "$base_arg" ]; then
    resolve_base "$base_arg"
  fi

  local test_env=() test_args=() need_nx_bin=0
  if [ -f "$pr_code_dir/nx.json" ]; then
    test_env=(NX_NO_CLOUD=true NX_DAEMON=false)
  fi
  if [ -n "$script_arg" ]; then
    has_pkg_script "$pr_code_dir" "$script_arg" || die 4 "no script '$script_arg' in package.json"
    test_args=("$pm" run "$script_arg")
  elif [ -f "$pr_code_dir/nx.json" ]; then
    [ -n "$base_sha" ] || resolve_base ""
    need_nx_bin=1
    if [ "$pm" = pnpm ]; then
      test_args=("$pm" exec nx affected -t test "--base=$base_sha" --head=HEAD)
    else
      test_args=("$pm" exec --no -- nx affected -t test "--base=$base_sha" --head=HEAD)
    fi
  else
    has_pkg_script "$pr_code_dir" test || die 4 "no test script in package.json (pass --script <name>)"
    test_args=("$pm" test)
  fi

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
  local test_cmd
  if [ ${#test_env[@]} -gt 0 ]; then
    test_cmd="${test_env[*]} ${test_args[*]}"
  else
    test_cmd="${test_args[*]}"
  fi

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

  if [ "$need_nx_bin" = 1 ]; then
    { [ -f "$pr_code_dir/node_modules/.bin/nx" ] && [ -x "$pr_code_dir/node_modules/.bin/nx" ]; } || die 4 "nx is not installed in this repo (node_modules/.bin/nx)"
  fi

  echo "th-review: running tests ($test_cmd)" >&2
  test_start="$SECONDS"
  if [ ${#test_env[@]} -gt 0 ]; then
    (cd "$pr_code_dir" && env "${test_env[@]}" "${test_args[@]}" >> "$log_file" 2>&1 </dev/null) || test_rc=$?
  else
    (cd "$pr_code_dir" && "${test_args[@]}" >> "$log_file" 2>&1 </dev/null) || test_rc=$?
  fi
  seconds=$((SECONDS - test_start))

  if [ "$json" = 1 ]; then
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -R . | jq -s --argjson exit "$test_rc" --argjson seconds "$seconds" --arg log "$log_file" \
      '{exit: $exit, seconds: $seconds, log: $log, failures: .}'
  else
    echo "th-review: tests exited $test_rc in ${seconds}s; log: $log_file" >&2
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -Rr '"  \(.)"' >&2
  fi
}
