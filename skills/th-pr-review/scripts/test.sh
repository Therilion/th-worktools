# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree

# Prints the tests' part of log $2 (from byte $1) without ANSI codes (nx forces color on runners) or blank lines.
test_output() {
  local esc
  esc="$(printf '\033')"
  tail -c +"$1" "$2" | LC_ALL=C sed -e "s/$esc\[[0-9;?]*[A-Za-z]//g" -e '/^[[:space:]]*$/d'
}

# Emits Nx's 'Failed tasks:' block, failure marker lines (cap 50, excluding eslint's '✖ N problems (0 errors' summaries) and, when test_rc != 0, the last 20 lines of the test portion of $1 (from byte $2+1).
emit_failures() {
  local log_file="$1" install_bytes="$2" test_rc="$3"
  local offset=$((install_bytes + 1))
  test_output "$offset" "$log_file" | LC_ALL=C awk '
    /^[ \t]*Failed tasks:[ \t\r]*$/ { in_ft = 1; print; next }
    in_ft && /^[ \t]*- / { print; next }
    { in_ft = 0 }
  ' || true
  test_output "$offset" "$log_file" | LC_ALL=C grep -a -F -e FAIL -e '✗' -e '✖' -e '×' -e '●' -e 'not ok' -e 'Error:' -e 'error TS' -e '  error  ' | LC_ALL=C grep -a -v -E '✖ [0-9]+ problems? \(0 errors' | head -n 50 || true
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
  local base_arg="" script_arg="" yes=0 json=0 timeout_s=540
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
      --timeout)
        [ $# -ge 2 ] || bad_usage "--timeout requires a whole number of seconds (0 = no limit)"
        case "$2" in
          ''|*[!0-9]*|???????*) bad_usage "--timeout requires a whole number of seconds (0 = no limit)" ;;
        esac
        timeout_s=$((10#$2))
        shift 2 ;;
      --yes) yes=1; shift ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  command -v gh >/dev/null || die 3 "missing dependency: gh"
  resolve_pr_worktree
  require_same_repo_pr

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
      test_args=("$pm" exec nx affected -t "typecheck,lint,test" "--base=$base_sha" --head=HEAD --output-style=static)
    else
      test_args=("$pm" exec --no -- nx affected -t "typecheck,lint,test" "--base=$base_sha" --head=HEAD --output-style=static)
    fi
  else
    has_pkg_script "$pr_code_dir" test || die 4 "no test script in package.json (pass --script <name>)"
    test_args=("$pm" test)
  fi

  # shellcheck disable=SC2034 # set by require_runner_deps, read by install_deps
  local prefix_bin=""
  require_runner_deps

  local was_clean=1 mutated=false log_file="$pr_dir/tests.log" pre_changed rc_status=0
  pre_changed="$(code_changed_paths)" || rc_status=$?
  [ "$rc_status" = 0 ] || exit "$rc_status"
  if [ -n "$pre_changed" ]; then
    was_clean=0
    mutated=true
    log_file="$pr_dir/tests.mutant.log"
  fi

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
        --argjson mutated "$mutated" \
        '{dry_run: true, install: $install, test: $test, log: $log, mutated: $mutated}'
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

  local install_bytes=0 test_start test_rc=0 seconds run_timed_out=0 timed_out=false
  # shellcheck disable=SC2034 # read by run_with_deadline
  local run_deadline=0
  if [ "$timeout_s" != 0 ]; then
    # shellcheck disable=SC2034 # read by run_with_deadline
    run_deadline=$((SECONDS + timeout_s))
  fi
  install_deps "$log_file"

  if [ "$need_nx_bin" = 1 ]; then
    { [ -f "$pr_code_dir/node_modules/.bin/nx" ] && [ -x "$pr_code_dir/node_modules/.bin/nx" ]; } || die 4 "nx is not installed in this repo (node_modules/.bin/nx)"
  fi

  echo "th-review: running tests ($test_cmd)" >&2
  test_start="$SECONDS"
  if [ ${#test_env[@]} -gt 0 ]; then
    run_with_deadline "$log_file" env "${test_env[@]}" "${test_args[@]}" || test_rc=$?
  else
    run_with_deadline "$log_file" "${test_args[@]}" || test_rc=$?
  fi
  seconds=$((SECONDS - test_start))
  if [ "$run_timed_out" = 1 ]; then
    timed_out=true
  fi

  if [ "$was_clean" = 1 ]; then
    warn_new_files "install or test"
  fi

  if [ "$json" = 1 ]; then
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -R . | jq -s --argjson exit "$test_rc" --argjson seconds "$seconds" --arg log "$log_file" --argjson mutated "$mutated" --argjson timed_out "$timed_out" \
      '{exit: $exit, seconds: $seconds, log: $log, mutated: $mutated, timed_out: $timed_out, failures: .}'
  else
    if [ "$timed_out" = true ]; then
      echo "th-review: tests timed out after ${timeout_s}s; log: $log_file" >&2
    else
      echo "th-review: tests exited $test_rc in ${seconds}s; log: $log_file" >&2
    fi
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -Rr '"  \(.)"' >&2
  fi
}
