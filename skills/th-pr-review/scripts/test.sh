# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree

# Prints the tests' part of log $2 (from byte $1) without ANSI/OSC 8/control codes (except tab and newline) or blank lines.
test_output() {
  local esc bel cr
  esc="$(printf '\033')"
  bel="$(printf '\007')"
  cr="$(printf '\r')"
  tail -c +"$1" "$2" | LC_ALL=C sed -E \
    -e "s/${esc}\][^${bel}${esc}]*(${bel}|${esc}\\\\)//g" \
    -e "s/${esc}\[[0-?]*[ -/]*[@-~]//g" \
    -e "s/${esc}[()][A-Za-z0-9]//g" \
    -e "s/${cr}//g" | LC_ALL=C tr -d '\000-\010\013-\037\177' | LC_ALL=C sed -e '/^[[:space:]]*$/d'
}

# Extracts Nx's 'Failed tasks:' block from stdin.
nx_failed_tasks() {
  LC_ALL=C awk '
    /^[ \t]*Failed tasks:[ \t\r]*$/ { in_ft = 1; print; next }
    in_ft && /^[ \t]*- / { print; next }
    { in_ft = 0 }
  '
}

# Emits Nx's 'Failed tasks:' block, failure marker lines (cap 50, excluding eslint's '✖ N problems (0 errors' summaries) and, when test_rc != 0, the last 20 lines of the test portion of $1 (from byte $2+1).
emit_failures() {
  local log_file="$1" install_bytes="$2" test_rc="$3"
  local offset=$((install_bytes + 1))
  test_output "$offset" "$log_file" | nx_failed_tasks || true
  test_output "$offset" "$log_file" | LC_ALL=C grep -a -F -e FAIL -e '✗' -e '✖' -e '×' -e '●' -e 'not ok' -e 'Error:' -e 'error TS' -e '  error  ' | LC_ALL=C grep -a -v -E '✖ [0-9]+ problems? \(0 errors' | head -n 50 || true
  if [ "$test_rc" -ne 0 ]; then
    test_output "$offset" "$log_file" | tail -n 20 || true
  fi
}

# Builds the JSON array for .projects from the first $7 bytes of Nx log $1 (show projects output), graph $2,
# git diff against $3, and test log $4 (offset $5, timed_out $6).
build_nx_projects_json() {
  local nx_graph_log="$1" nx_graph_file="$2" base_sha="$3" log_file="$4" install_bytes="$5" timed_out_json="$6" proj_bytes="$7"
  local offset=$((install_bytes + 1)) nx_tmp mb="" out=""
  { [ -f "$nx_graph_log" ] && [ -r "$nx_graph_log" ] && [ -f "$nx_graph_file" ] && [ -r "$nx_graph_file" ]; } || { echo null; return 0; }

  nx_tmp="$(mktemp -d "${TMPDIR:-/tmp}/th-nx.XXXXXX" 2>/dev/null)" || { echo null; return 0; }
  if ! mb="$(git -C "$pr_code_dir" merge-base "$base_sha" HEAD 2>/dev/null)"; then
    echo "th-review: warning: no merge base between $base_sha and HEAD; omitting projects" >&2
    rm -rf "$nx_tmp"
    echo null
    return 0
  fi
  if ! git -C "$pr_code_dir" -c core.quotePath=false diff -z --name-only --no-renames "$mb" HEAD > "$nx_tmp/diff" 2>/dev/null; then
    echo "th-review: warning: git diff failed; omitting projects" >&2
    rm -rf "$nx_tmp"
    echo null
    return 0
  fi
  head -c "$proj_bytes" "$nx_graph_log" > "$nx_tmp/projects" 2>/dev/null || : > "$nx_tmp/projects"
  test_output "$offset" "$log_file" | nx_failed_tasks > "$nx_tmp/failed" || true
  test_output "$offset" "$log_file" | LC_ALL=C awk '/^> nx run [^ \t]+/ { print $4 }' > "$nx_tmp/headers" || true

  out="$(jq -cn \
    --argjson timed_out "$timed_out_json" \
    --rawfile proj_log "$nx_tmp/projects" \
    --rawfile graph_raw "$nx_graph_file" \
    --rawfile diff_raw "$nx_tmp/diff" \
    --rawfile failed_raw "$nx_tmp/failed" \
    --rawfile headers_raw "$nx_tmp/headers" \
    '
      ($proj_log
        | split("\n")
        | map(sub("\r$"; ""))
        | map(select(startswith("[")))
        | map(try fromjson catch null)
        | map(select(type == "array" and all(type == "string")))
        | if length == 0 then null else .[-1] end
      ) as $proj_names
      | (try ($graph_raw | fromjson) catch null) as $g
      | if ($proj_names == null)
           or ($g | type != "object")
           or ($g.graph | type != "object")
           or ($g.graph.nodes | type != "object")
           or ($g.tasks | type != "object")
           or ($g.tasks.tasks | type != "object")
        then null
        else
          [ $g.graph.nodes | to_entries[]
            | select((.value | type == "object") and (.value.data | type == "object") and (.value.data.root | type == "string") and ((.value.data.root | length) > 0))
            | {
                name: .key,
                root: .value.data.root,
                rank: (if .value.data.root == "." then 0 else (.value.data.root | length) end)
              }
          ] as $nodes
          | (reduce ($diff_raw | split("\u0000") | map(select(length > 0)))[] as $f (
              {};
              ([ $nodes[] | select(.root as $r | $r == "." or ($f | startswith($r + "/"))) ] | max_by(.rank)) as $owner
              | if $owner != null then . + {($owner.name): true} else . end
            )) as $in_diff
          | (reduce ($failed_raw | split("\n") | map(select(test("^[ \\t]*- ")) | sub("^[ \\t]*-[ \\t]*"; "") | sub("[ \\t\\r]*$"; "")) | map(select(length > 0)))[] as $k ({}; . + {($k): true})) as $failed
          | (reduce ($headers_raw | split("\n") | map(select(length > 0)))[] as $k ({}; . + {($k): true})) as $headers
          | (reduce ($g.tasks.tasks | to_entries[]
              | select(
                  (.value | type == "object")
                  and (.value.target | type == "object")
                  and (.value.target.project | type == "string")
                  and (.value.target.target | type == "string")
                  and (.value.target.target == "typecheck" or .value.target.target == "lint" or .value.target.target == "test")
                )) as $e (
              {};
              .[$e.value.target.project][$e.value.target.target] = $e.key
            )) as $task_ids
          | [ ($proj_names | sort)[] as $p |
              {
                name: $p,
                in_diff: ($in_diff[$p] // false),
                tasks: [
                  ("typecheck", "lint", "test") as $t
                  | ($task_ids[$p][$t] // null) as $id
                  | select($id != null)
                  | {
                      target: $t,
                      status: (
                        if $failed[$id] then "failed"
                        elif ($headers[$id] and ($timed_out | not)) then "success"
                        else "unknown"
                        end
                      )
                    }
                ]
              }
            ]
        end
    ' 2>/dev/null || echo null)"
  rm -rf "$nx_tmp"
  printf '%s\n' "${out:-null}"
}

# Returns 0 if $1/package.json defines a non-empty string .scripts[$2].
has_pkg_script() {
  local pkg="$1/package.json" name="$2"
  [ -f "$pkg" ] && [ -r "$pkg" ] && jq -e --arg s "$name" \
    'type == "object" and (.scripts | type == "object") and (.scripts[$s] | type == "string" and length > 0)' \
    "$pkg" >/dev/null 2>&1
}

review_test() {
  local base_arg="" script_arg="" projects_arg="" yes=0 json=0 timeout_s=540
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
      --projects)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--projects requires a comma-separated list of Nx projects"
        case "$2" in
          -*) bad_usage "invalid project list: $2" ;;
          *[!,]*) ;;
          *) bad_usage "--projects requires a comma-separated list of Nx projects" ;;
        esac
        projects_arg="$2"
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
  { [ -z "$projects_arg" ] || [ -z "$script_arg" ]; } || bad_usage "--projects and --script cannot be used together"

  command -v gh >/dev/null || die 3 "missing dependency: gh"
  resolve_pr_worktree
  { [ -z "$projects_arg" ] || [ -f "$pr_code_dir/nx.json" ]; } || die 2 "--projects requires an Nx workspace (nx.json)"
  require_same_repo_pr

  local deps_prefix="" conf_test_cmd=""
  read_review_conf

  local pm="" sub=()
  detect_pm "$pr_code_dir"
  if [ -n "$pm" ]; then
    conf_test_cmd=""
  elif [ -z "$conf_test_cmd" ]; then
    die 4 "no supported lockfile (pnpm-lock.yaml or package-lock.json); to run tests here, add 'test $repo <command>' to ${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/review.conf"
  elif [ -n "$script_arg$projects_arg" ]; then
    die 2 "--script and --projects cannot be used with the test command in review.conf"
  fi

  # shellcheck disable=SC2034 # base and base_name are set by resolve_base
  local base="" base_name="" base_sha=""
  if [ -n "$base_arg" ]; then
    resolve_base "$base_arg"
  fi

  local test_env=() test_args=() nx_prefix=() need_nx_bin=0 nx_affected=0
  if [ -f "$pr_code_dir/nx.json" ]; then
    test_env=(NX_NO_CLOUD=true NX_DAEMON=false)
  fi
  if [ -n "$conf_test_cmd" ]; then
    test_args=(bash -c -- "$conf_test_cmd")
  elif [ -n "$script_arg" ]; then
    has_pkg_script "$pr_code_dir" "$script_arg" || die 4 "no script '$script_arg' in package.json"
    test_args=("$pm" run "$script_arg")
  elif [ -f "$pr_code_dir/nx.json" ]; then
    local nx_subcmd=()
    need_nx_bin=1
    if [ -n "$projects_arg" ]; then
      nx_subcmd=(run-many -t "typecheck,lint,test" "--projects=$projects_arg" --output-style=static)
    else
      [ -n "$base_sha" ] || resolve_base ""
      nx_affected=1
      nx_subcmd=(affected -t "typecheck,lint,test" "--base=$base_sha" --head=HEAD --output-style=static)
    fi
    if [ "$pm" = pnpm ]; then
      nx_prefix=("$pm" exec nx)
    else
      nx_prefix=("$pm" exec --no -- nx)
    fi
    test_args=("${nx_prefix[@]}" "${nx_subcmd[@]}")
  else
    has_pkg_script "$pr_code_dir" test || die 4 "no test script in package.json (pass --script <name>)"
    test_args=("$pm" test)
  fi

  # shellcheck disable=SC2034 # set by require_runner_deps, read by install_deps
  local prefix_bin="" skip_install=0
  if [ -n "$pm" ] && deps_installed; then
    skip_install=1
    deps_prefix=""
  fi
  [ -n "$conf_test_cmd" ] || require_runner_deps

  local was_clean=1 mutated=false log_file="$pr_dir/tests.log" pre_changed rc_status=0
  pre_changed="$(code_changed_paths)" || rc_status=$?
  [ "$rc_status" = 0 ] || exit "$rc_status"
  if [ -n "$pre_changed" ]; then
    was_clean=0
    mutated=true
    log_file="$pr_dir/tests.mutant.log"
  fi

  local install_cmd="" test_cmd="$conf_test_cmd"
  if [ -z "$conf_test_cmd" ]; then
    [ "$skip_install" = 1 ] || install_cmd="${deps_prefix:+$deps_prefix }$pm ${sub[*]}"
    test_cmd="${test_args[*]}"
  fi
  if [ ${#test_env[@]} -gt 0 ]; then
    test_cmd="${test_env[*]} $test_cmd"
  fi

  if [ "$yes" = 0 ]; then
    if [ "$json" = 1 ]; then
      jq -n \
        --arg install "$install_cmd" \
        --arg test "$test_cmd" \
        --arg log "$log_file" \
        --argjson mutated "$mutated" \
        '{dry_run: true, install: (if $install == "" then null else $install end), test: $test, log: $log, mutated: $mutated}'
    else
      {
        echo "th-review: dry-run (pass --yes to run the PR's code)"
        if [ "$skip_install" = 1 ]; then
          echo "  install: skipped (dependencies unchanged)"
        elif [ -n "$install_cmd" ]; then
          echo "  install: $install_cmd"
        fi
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
  if [ -n "$conf_test_cmd" ]; then
    { : > "$log_file"; } 2>/dev/null || die 1 "cannot write $log_file"
  else
    install_deps "$log_file"
  fi

  if [ "$need_nx_bin" = 1 ]; then
    { [ -f "$pr_code_dir/node_modules/.bin/nx" ] && [ -x "$pr_code_dir/node_modules/.bin/nx" ]; } || die 4 "nx is not installed in this repo (node_modules/.bin/nx)"
  fi

  # nx run-many ignores unknown names ("No tasks were run", exit 0): check them first.
  if [ -n "$projects_arg" ]; then
    local nx_list nx_list_rc=0 unknown="" unknown_rc=0
    nx_list="$(mktemp "${TMPDIR:-/tmp}/th-nx-list.XXXXXX")" || die 1 "cannot create temporary file"
    run_with_deadline "$nx_list" env "${test_env[@]}" "${nx_prefix[@]}" show projects --json || nx_list_rc=$?
    if [ "$run_timed_out" = 0 ]; then
      if [ "$nx_list_rc" = 0 ]; then
        unknown="$(jq -Rrs --arg want "$projects_arg" '
          (split("\n") | map(sub("\r$"; "")) | map(select(startswith("[")))
            | map(try fromjson catch null) | map(select(type == "array" and all(type == "string")))
            | if length == 0 then error("no project list") else .[-1] end) as $known
          | [$want | split(",")[] | select(length > 0) | select(. as $p | any($known[]; . == $p) | not)] | join(",")
        ' "$nx_list" 2>/dev/null)" || unknown_rc=$?
      fi
      if [ "$nx_list_rc" != 0 ] || [ "$unknown_rc" != 0 ]; then
        echo "th-review: warning: cannot list Nx projects; not checking --projects names" >&2
      fi
    fi
    rm -f "$nx_list"
    [ -z "$unknown" ] || die 2 "unknown Nx project(s): $unknown"
  fi

  local nx_graph_log="$pr_dir/nx-graph.log" nx_graph_file="$pr_dir/nx-graph.json"
  local nx_meta_ok=0 nx_proj_bytes=0
  if [ "$nx_affected" = 1 ] && [ "$json" = 1 ]; then
    local nx_proj_rc=0 nx_graph_rc=0
    { : > "$nx_graph_log"; } 2>/dev/null || true
    rm -f "$nx_graph_file"
    run_with_deadline "$nx_graph_log" env "${test_env[@]}" "${nx_prefix[@]}" show projects --affected "--base=$base_sha" --head=HEAD --json || nx_proj_rc=$?
    nx_proj_bytes="$(wc -c < "$nx_graph_log" | tr -d '[:space:]')" || nx_proj_bytes=0
    if [ "$nx_proj_rc" = 0 ] && [ "$run_timed_out" = 0 ]; then
      run_with_deadline "$nx_graph_log" env "${test_env[@]}" "${nx_prefix[@]}" affected -t "typecheck,lint,test" "--base=$base_sha" --head=HEAD "--graph=$nx_graph_file" || nx_graph_rc=$?
      if [ "$nx_graph_rc" = 0 ] && [ "$run_timed_out" = 0 ]; then
        nx_meta_ok=1
      fi
    fi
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
    local has_projects_json=false projects_tmp="" jq_rc=0
    projects_tmp="$(mktemp "${TMPDIR:-/tmp}/th-projects.XXXXXX")" || die 1 "cannot create temporary file"
    printf 'null\n' > "$projects_tmp"
    if [ "$nx_affected" = 1 ]; then
      has_projects_json=true
      if [ "$nx_meta_ok" = 1 ]; then
        build_nx_projects_json "$nx_graph_log" "$nx_graph_file" "$base_sha" "$log_file" "$install_bytes" "$timed_out" "$nx_proj_bytes" > "$projects_tmp"
      fi
    fi
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -R . | jq -s \
      --argjson exit "$test_rc" \
      --argjson seconds "$seconds" \
      --arg log "$log_file" \
      --argjson mutated "$mutated" \
      --argjson timed_out "$timed_out" \
      --argjson has_projects "$has_projects_json" \
      --slurpfile projects "$projects_tmp" \
      '{exit: $exit, seconds: $seconds, log: $log, mutated: $mutated, timed_out: $timed_out, failures: .} + (if $has_projects then {projects: $projects[0]} else {} end)' || jq_rc=$?
    rm -f "$projects_tmp"
    [ "$jq_rc" = 0 ] || exit "$jq_rc"
  else
    if [ "$timed_out" = true ]; then
      echo "th-review: tests timed out after ${timeout_s}s; log: $log_file" >&2
    else
      echo "th-review: tests exited $test_rc in ${seconds}s; log: $log_file" >&2
    fi
    emit_failures "$log_file" "$install_bytes" "$test_rc" | jq -Rr '"  \(.)"' >&2
  fi
}
