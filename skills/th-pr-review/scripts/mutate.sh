# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree, resolve_base, detect_pm, read_review_conf, require_runner_deps

_mutate_tmp_dir=""

_cleanup_mutate_tmp() {
  [ -z "${_mutate_tmp_dir:-}" ] || rm -rf "$_mutate_tmp_dir"
}

# Returns 0 if path $1 is a non-test, non-.d.ts JS/TS source file.
is_mutable_js_ts() {
  local p="$1" base="${1##*/}"
  case "$base" in
    *.d.ts|*.test.*|*.spec.*) return 1 ;;
  esac
  case "/$p/" in
    */__tests__/*|*/__mocks__/*) return 1 ;;
  esac
  case "$base" in
    *.js|*.ts|*.jsx|*.tsx|*.mjs|*.cjs) return 0 ;;
    *) return 1 ;;
  esac
}

# Returns 0 if $1/package.json lists @stryker-mutator/core in devDependencies.
has_stryker_dep() {
  local pkg="$1/package.json"
  [ -f "$pkg" ] && [ -r "$pkg" ] && jq -e \
    'type == "object" and (.devDependencies | type == "object") and (.devDependencies["@stryker-mutator/core"] | type == "string" and length > 0)' \
    "$pkg" >/dev/null 2>&1
}

# Finds a Stryker config file in $1 (in Stryker's search order) and sets $stryker_cfg; returns 1 if none found.
find_stryker_config() {
  local prefix suffix ext f
  for prefix in "" "."; do
    for suffix in ".conf" ".config"; do
      for ext in json js mjs cjs; do
        f="$1/${prefix}stryker${suffix}.${ext}"
        if [ -f "$f" ] && [ -r "$f" ]; then
          stryker_cfg="$f"
          return 0
        fi
      done
    done
  done
  return 1
}

# Collects changed new-side JS/TS line ranges from merge-base($1, HEAD)..HEAD.
# Sets $mutate_ranges (path:start-end entries) and $mutated_files (unique paths).
collect_mutate_ranges() {
  local base_ref="$1" ranges_raw path start end last_file="" last_skipped=""
  ranges_raw="$(diff_new_hunks "$base_ref" 0)" || exit $?
  mutate_ranges=()
  mutated_files=()
  [ -n "$ranges_raw" ] || return 0
  while IFS=$'\t' read -r path start end; do
    [ -n "$path" ] || continue
    is_mutable_js_ts "$path" || continue
    case "$path" in
      *,*|*:*|*"["*|*"]"*|*"*"*|*"?"*|*"{"*|*"}"*|*"!"*|*"("*|*")"*)
        if [ "$path" != "$last_skipped" ]; then
          echo "th-review: warning: skipping path with unsupported characters for --mutate: $path" >&2
          last_skipped="$path"
        fi
        continue ;;
    esac
    mutate_ranges+=("$path:$start-$end")
    if [ "$path" != "$last_file" ]; then
      mutated_files+=("$path")
      last_file="$path"
    fi
  done <<<"$ranges_raw"
}

# Writes wrapper config $1 importing/reading repo Stryker config $2.
write_stryker_wrapper() {
  local wrapper="$1" cfg="$2" literal
  case "$cfg" in
    *.json)
      literal="$(jq -rn --arg p "$cfg" '$p | tojson')"
      cat > "$wrapper" <<EOF
import { readFileSync } from "node:fs";
const repo = JSON.parse(readFileSync($literal, "utf8"));
export default {
  ...repo,
  jsonReporter: { ...repo?.jsonReporter, fileName: "../mutation.json" },
  incremental: false,
  inPlace: false,
  thresholds: { ...repo?.thresholds, break: null },
  tempDirName: ".stryker-tmp",
};
EOF
      ;;
    *)
      literal="$(jq -rn --arg p "$cfg" '($p | split("/") | map(@uri) | join("/")) | "file://" + . | tojson')"
      cat > "$wrapper" <<EOF
import repoMod from $literal;
const repo = repoMod?.default ?? repoMod;
export default {
  ...repo,
  jsonReporter: { ...repo?.jsonReporter, fileName: "../mutation.json" },
  incremental: false,
  inPlace: false,
  thresholds: { ...repo?.thresholds, break: null },
  tempDirName: ".stryker-tmp",
};
EOF
      ;;
  esac
}

# Summarizes Stryker report $1 (stripping $2 prefix from file keys, using $3 mutated array) into one JSON object.
summarize_mutation_json() {
  local json_file="$1" code_prefix="$2" mutated_json="$3"
  jq -c --arg prefix "$code_prefix" --argjson mutated "$mutated_json" '
    def relpath: if startswith($prefix) then .[$prefix | length :] else . end;
    (.files // {}) as $files
    | [ $files | to_entries[] | .key as $k | (.value.mutants // [])[] | . + { _file: ($k | relpath) } ] as $all
    | ([ $all[] | select(.status == "Killed") ] | length) as $killed
    | ([ $all[] | select(.status == "Survived") ] | length) as $survived
    | ([ $all[] | select(.status == "NoCoverage") ] | length) as $no_coverage
    | ([ $all[] | select(.status == "Timeout") ] | length) as $timeout
    | ($killed + $timeout + $survived + $no_coverage) as $valid
    | (if $valid == 0 then null else (((($killed + $timeout) * 10000 / $valid) | round) / 100) end) as $score
    | ([ $all[] | select(.status == "Survived") | {file: ._file, line: .location.start.line, mutator: .mutatorName, replacement: .replacement} ][:30]) as $survivors
    | {
        score: $score,
        killed: $killed,
        survived: $survived,
        no_coverage: $no_coverage,
        timeout: $timeout,
        mutated: $mutated,
        survivors: $survivors
      }
  ' "$json_file"
}

review_mutate() {
  local base_arg="" yes=0 json=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --base)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--base requires a branch name"
        case "$2" in -*) bad_usage "--base requires a branch name, got option: $2" ;; esac
        base_arg="$2"
        shift 2 ;;
      --yes) yes=1; shift ;;
      --json) json=1; shift ;;
      *) bad_arg "$1" ;;
    esac
  done

  command -v gh >/dev/null || die 3 "missing dependency: gh"
  resolve_pr_worktree
  require_clean_code
  require_same_repo_pr

  local deps_prefix=""
  read_review_conf

  local pm="" sub=()
  detect_pm "$pr_code_dir"
  [ -n "$pm" ] || die 4 "no supported lockfile (pnpm-lock.yaml or package-lock.json)"

  local stryker_cfg=""
  has_stryker_dep "$pr_code_dir" || die 4 "stryker is not configured in this repo"
  find_stryker_config "$pr_code_dir" || die 4 "stryker is not configured in this repo"

  # shellcheck disable=SC2034 # base_name and base_sha are set by resolve_base
  local base="" base_name="" base_sha=""
  resolve_base "$base_arg"

  # shellcheck disable=SC2034 # set by require_runner_deps, read by install_deps
  local prefix_bin=""
  require_runner_deps

  local mutate_ranges=() mutated_files=()
  collect_mutate_ranges "refs/remotes/$base"

  if [ ${#mutate_ranges[@]} -eq 0 ]; then
    if [ "$json" = 1 ]; then
      jq -n '{score: null, killed: 0, survived: 0, no_coverage: 0, timeout: 0, mutated: [], survivors: []}'
    else
      echo "th-review: no JS/TS lines to mutate" >&2
    fi
    return 0
  fi

  local mutate_spec="" r
  for r in "${mutate_ranges[@]}"; do
    mutate_spec="${mutate_spec:+$mutate_spec,}$r"
  done

  local log_file="$pr_dir/mutation.log"
  local wrapper_file="$pr_dir/stryker.config.mjs"
  local mutation_file="$pr_dir/mutation.json"
  local install_cmd="${deps_prefix:+$deps_prefix }$pm ${sub[*]}"

  local mutate_env=() mutate_args=()
  if [ -f "$pr_code_dir/nx.json" ]; then
    mutate_env=(NX_NO_CLOUD=true NX_DAEMON=false)
  fi
  if [ "$pm" = pnpm ]; then
    mutate_args=("$pm" exec stryker run "$wrapper_file" --reporters json --mutate "$mutate_spec" --fileLogLevel off --cleanTempDir always --allowEmpty)
  else
    mutate_args=("$pm" exec --no -- stryker run "$wrapper_file" --reporters json --mutate "$mutate_spec" --fileLogLevel off --cleanTempDir always --allowEmpty)
  fi

  local mutate_cmd
  if [ ${#mutate_env[@]} -gt 0 ]; then
    mutate_cmd="${mutate_env[*]} ${mutate_args[*]}"
  else
    mutate_cmd="${mutate_args[*]}"
  fi

  local mutated_json
  mutated_json="$(printf '%s\n' "${mutated_files[@]}" | jq -R . | jq -s .)"

  if [ "$yes" = 0 ]; then
    if [ "$json" = 1 ]; then
      jq -n \
        --arg install "$install_cmd" \
        --arg mutate "$mutate_cmd" \
        --arg log "$log_file" \
        --argjson mutated "$mutated_json" \
        '{dry_run: true, install: $install, mutate: $mutate, log: $log, mutated: $mutated}'
    else
      {
        echo "th-review: dry-run (pass --yes to run the PR's code)"
        echo "  install: $install_cmd"
        echo "  mutate:  $mutate_cmd"
        echo "  log:     $log_file"
      } >&2
    fi
    return 0
  fi

  local stryker_rc=0
  rm -f "$mutation_file"
  install_deps "$log_file"

  { [ -f "$pr_code_dir/node_modules/.bin/stryker" ] && [ -x "$pr_code_dir/node_modules/.bin/stryker" ]; } || die 4 "stryker is not installed in this repo (node_modules/.bin/stryker)"

  write_stryker_wrapper "$wrapper_file" "$stryker_cfg"

  _mutate_tmp_dir="$pr_code_dir/.stryker-tmp"
  trap '_cleanup_mutate_tmp' EXIT
  trap '_cleanup_mutate_tmp; exit 130' INT
  trap '_cleanup_mutate_tmp; exit 143' TERM

  echo "th-review: running stryker ($mutate_cmd)" >&2
  if [ ${#mutate_env[@]} -gt 0 ]; then
    (cd "$pr_code_dir" && env "${mutate_env[@]}" "${mutate_args[@]}" >> "$log_file" 2>&1 </dev/null) || stryker_rc=$?
  else
    (cd "$pr_code_dir" && "${mutate_args[@]}" >> "$log_file" 2>&1 </dev/null) || stryker_rc=$?
  fi

  _cleanup_mutate_tmp
  _mutate_tmp_dir=""
  trap - EXIT INT TERM

  if [ "$stryker_rc" -ne 0 ] || [ ! -f "$mutation_file" ] || [ ! -r "$mutation_file" ] || ! jq -e 'type == "object"' "$mutation_file" >/dev/null 2>&1; then
    tail -n 20 "$log_file" >&2 || true
    die 1 "stryker failed (exit $stryker_rc); see $log_file"
  fi

  local summary_json
  summary_json="$(summarize_mutation_json "$mutation_file" "$pr_code_dir/" "$mutated_json")" || die 1 "failed to parse $mutation_file"

  warn_new_files "install or stryker"

  if [ "$json" = 1 ]; then
    printf '%s\n' "$summary_json"
  else
    printf '%s' "$summary_json" | jq -r --arg log "$log_file" '
      "th-review: mutation score \(if .score == null then "n/a" else "\(.score)%" end) (killed \(.killed), survived \(.survived), no coverage \(.no_coverage), timeout \(.timeout)); log: \($log)",
      (.survivors[] | "  \(.file):\(.line) \(.mutator) -> \(.replacement // "" | tostring | gsub("\\s+"; " "))")
    ' >&2
  fi
}
