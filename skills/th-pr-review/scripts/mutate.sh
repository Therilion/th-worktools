# shellcheck shell=bash
# shellcheck source=lib.sh source-path=SCRIPTDIR
# shellcheck disable=SC2154 # variables set by resolve_pr_worktree, resolve_base, detect_pm, read_review_conf, require_runner_deps

_mutate_tmp_dir=""
_mutate_reports_dir=""

_cleanup_mutate_tmp() {
  [ -z "${_mutate_tmp_dir:-}" ] || rm -rf "$_mutate_tmp_dir"
  [ -z "${_mutate_reports_dir:-}" ] || rm -rf "$_mutate_reports_dir"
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

# Finds the closest Stryker config walking up from $2's directory to root $1 (inclusive).
# Sets $stryker_cfg; returns 1 if none found.
find_closest_stryker_config() {
  local root_dir="$1" rel_path="$2" dir
  case "$rel_path" in
    */*) dir="$root_dir/${rel_path%/*}" ;;
    *) dir="$root_dir" ;;
  esac
  while true; do
    if find_stryker_config "$dir"; then
      return 0
    fi
    [ "$dir" != "$root_dir" ] || return 1
    dir="${dir%/*}"
  done
}

# Collects changed new-side JS/TS line ranges from merge-base($1, HEAD)..HEAD.
# Sets $mutate_ranges (path:start-end entries).
collect_mutate_ranges() {
  local base_ref="$1" ranges_raw path start end last_skipped=""
  ranges_raw="$(diff_new_hunks "$base_ref" 0)" || exit $?
  mutate_ranges=()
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

NODE_MUTATE_FILTER_JS=""
IFS= read -r -d '' NODE_MUTATE_FILTER_JS <<'JS' || true
import { readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [cfgPath, listPath, outPath] = process.argv.slice(1);
const files = readFileSync(listPath, "utf8").split("\n").filter(Boolean);

let cfg;
if (cfgPath.endsWith(".json")) {
  cfg = JSON.parse(readFileSync(cfgPath, "utf8"));
} else {
  const mod = await import(pathToFileURL(cfgPath).href);
  cfg = mod?.default ?? mod;
}

const mutate = cfg?.mutate;
if (!Array.isArray(mutate) || mutate.some((p) => typeof p !== "string")) {
  writeFileSync(outPath, JSON.stringify({ kept: files, dropped: [] }) + "\n");
  process.exit(0);
}

const kept = [];
const dropped = [];
for (const f of files) {
  let included = false;
  for (const raw of mutate) {
    if (raw.startsWith("!")) {
      const pat = raw.slice(1).replace(/^\.\//, "");
      if (path.matchesGlob(f, pat)) included = false;
    } else {
      const pat = raw.replace(/^\.\//, "");
      if (path.matchesGlob(f, pat)) included = true;
    }
  }
  if (included) kept.push(f);
  else dropped.push(f);
}
writeFileSync(outPath, JSON.stringify({ kept, dropped }) + "\n");
JS

# Filters candidate files ($2...) against config $1's mutate patterns via Node, under
# run_with_deadline with $mutate_env, logging to $log_file and using $_mutate_reports_dir.
# Sets $kept_files and $dropped_files arrays; on timeout returns with run_timed_out=1.
filter_files_by_config_mutate() {
  local cfg="$1" out="" f rc=0 list_file="$_mutate_reports_dir/filter.in" out_file="$_mutate_reports_dir/filter.out"
  shift
  kept_files=()
  dropped_files=()
  run_timed_out=0
  [ $# -gt 0 ] || return 0
  printf '%s\n' "$@" > "$list_file" || die 1 "cannot write $list_file"
  rm -f "$out_file"
  run_with_deadline "$log_file" env ${mutate_env[@]+"${mutate_env[@]}"} \
    node --no-warnings --input-type=module -e "$NODE_MUTATE_FILTER_JS" "$cfg" "$list_file" "$out_file" || rc=$?
  [ "$run_timed_out" = 0 ] || return 0
  if ! { [ "$rc" = 0 ] && out="$(cat "$out_file" 2>/dev/null)" \
    && printf '%s' "$out" | jq -e 'type == "object" and (.kept | type == "array") and (.dropped | type == "array")' >/dev/null 2>&1; }; then
    tail -n 20 "$log_file" >&2 || true
    die 1 "failed to read stryker config: ${cfg#"$pr_code_dir/"}; see $log_file"
  fi
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    kept_files+=("$f")
  done < <(printf '%s' "$out" | jq -r '.kept[]')
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    dropped_files+=("$f")
  done < <(printf '%s' "$out" | jq -r '.dropped[]')
}

# Builds $mutate_args and $mutate_cmd for $pm, $wrapper_file, $mutate_spec and optional $mutate_env.
build_stryker_cmd() {
  local wrapper_file="$1" mutate_spec="$2"
  if [ "$pm" = pnpm ]; then
    mutate_args=("$pm" exec stryker run "$wrapper_file" --reporters json --mutate "$mutate_spec" --fileLogLevel off --cleanTempDir always --allowEmpty)
  else
    mutate_args=("$pm" exec --no -- stryker run "$wrapper_file" --reporters json --mutate "$mutate_spec" --fileLogLevel off --cleanTempDir always --allowEmpty)
  fi
  if [ ${#mutate_env[@]} -gt 0 ]; then
    mutate_cmd="${mutate_env[*]} ${mutate_args[*]}"
  else
    mutate_cmd="${mutate_args[*]}"
  fi
}

# Prints summary JSON ($1) to stdout if $2=1, or human summary + survivors to stderr with log $3.
emit_mutation_summary() {
  local summary_json="$1" json_mode="$2" log_file="$3"
  if [ "$json_mode" = 1 ]; then
    printf '%s\n' "$summary_json"
  else
    printf '%s' "$summary_json" | jq -r --arg log "$log_file" '
      "th-review: mutation score \(if .score == null then "n/a" else "\(.score)%" end) (killed \(.killed), survived \(.survived), no coverage \(.no_coverage), timeout \(.timeout)); log: \($log)",
      (.survivors[] | "  \(.file):\(.line) \(.mutator) -> \(.replacement // "" | tostring | gsub("\\s+"; " "))")
    ' >&2
  fi
}

# Populates $cfg_files (and $mutate_spec with all ranges) for config $1 from $matched_cfgs/$matched_ranges.
collect_cfg_entries() {
  local target_cfg="$1" j path last_f=""
  cfg_files=()
  mutate_spec=""
  for ((j = 0; j < ${#matched_cfgs[@]}; j++)); do
    [ "${matched_cfgs[$j]}" = "$target_cfg" ] || continue
    mutate_spec="${mutate_spec:+$mutate_spec,}${matched_ranges[$j]}"
    path="${matched_ranges[$j]%:*}"
    if [ "$path" != "$last_f" ]; then
      cfg_files+=("$path")
      last_f="$path"
    fi
  done
}

# Groups $mutate_ranges by closest Stryker config.
# Sets $group_cfgs (sorted unique config paths), $matched_cfgs and $matched_ranges.
# Exits 4 if no range has a config; warns once per skipped file if at least one config matched.
group_ranges_by_config() {
  local r path last_file="" last_cfg="" stryker_cfg=""
  local no_cfg_files=() f c
  matched_cfgs=()
  matched_ranges=()
  group_cfgs=()

  for r in "${mutate_ranges[@]}"; do
    path="${r%:*}"
    if [ "$path" != "$last_file" ]; then
      last_file="$path"
      stryker_cfg=""
      if find_closest_stryker_config "$pr_code_dir" "$path"; then
        last_cfg="$stryker_cfg"
      else
        last_cfg=""
        no_cfg_files+=("$path")
      fi
    fi
    if [ -n "$last_cfg" ]; then
      matched_cfgs+=("$last_cfg")
      matched_ranges+=("$r")
    fi
  done

  [ ${#matched_cfgs[@]} -gt 0 ] || die 4 "stryker is not configured in this repo"

  for f in ${no_cfg_files[@]+"${no_cfg_files[@]}"}; do
    echo "th-review: warning: no stryker config for $f; skipped" >&2
  done

  while IFS= read -r c; do
    [ -n "$c" ] || continue
    group_cfgs+=("$c")
  done < <(printf '%s\n' "${matched_cfgs[@]}" | LC_ALL=C sort -u)
}

# Prints an empty mutation summary JSON object with timed_out $1 (default false).
empty_mutation_json() {
  jq -n --argjson timed_out "${1:-false}" \
    '{score: null, killed: 0, survived: 0, no_coverage: 0, timeout: 0, timed_out: $timed_out, mutated: [], survivors: [], no_coverage_mutants: []}'
}

# Summarizes Stryker report $1 (stripping $2 prefix from file keys, using $3 mutated array and $4 timed_out boolean) into one JSON object.
summarize_mutation_json() {
  local json_file="$1" code_prefix="$2" mutated_json="$3" timed_out_json="${4:-false}"
  jq -c --arg prefix "$code_prefix" --argjson mutated "$mutated_json" --argjson timed_out "$timed_out_json" '
    def relpath: if startswith($prefix) then .[$prefix | length :] else . end;
    def mutant_summary: {file: ._file, line: .location.start.line, mutator: .mutatorName, replacement: .replacement};
    (.files // {}) as $files
    | [ $files | to_entries[] | .key as $k | (.value.mutants // [])[] | . + { _file: ($k | relpath) } ] as $all
    | ([ $all[] | select(.status == "Killed") ] | length) as $killed
    | ([ $all[] | select(.status == "Survived") ] | length) as $survived
    | ([ $all[] | select(.status == "NoCoverage") ] | length) as $no_coverage
    | ([ $all[] | select(.status == "Timeout") ] | length) as $timeout
    | ($killed + $timeout + $survived + $no_coverage) as $valid
    | (if $valid == 0 then null else (((($killed + $timeout) * 10000 / $valid) | round) / 100) end) as $score
    | ([ $all[] | select(.status == "Survived") | mutant_summary ][:30]) as $survivors
    | ([ $all[] | select(.status == "NoCoverage") | mutant_summary ][:30]) as $no_coverage_mutants
    | {
        score: $score,
        killed: $killed,
        survived: $survived,
        no_coverage: $no_coverage,
        timeout: $timeout,
        timed_out: $timed_out,
        mutated: $mutated,
        survivors: $survivors,
        no_coverage_mutants: $no_coverage_mutants
      }
  ' "$json_file"
}

review_mutate() {
  local base_arg="" yes=0 json=0 timeout_s=540
  while [ $# -gt 0 ]; do
    case "$1" in
      --base)
        { [ $# -ge 2 ] && [ -n "$2" ]; } || bad_usage "--base requires a branch name"
        case "$2" in -*) bad_usage "--base requires a branch name, got option: $2" ;; esac
        base_arg="$2"
        shift 2 ;;
      --timeout)
        [ $# -ge 2 ] || bad_usage "--timeout requires a whole number of seconds (0 = no limit)"
        case "$2" in ''|*[!0-9]*|???????*) bad_usage "--timeout requires a whole number of seconds (0 = no limit)" ;; esac
        timeout_s=$((10#$2))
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

  has_stryker_dep "$pr_code_dir" || die 4 "stryker is not configured in this repo"

  # shellcheck disable=SC2034 # base_name and base_sha are set by resolve_base
  local base="" base_name="" base_sha=""
  resolve_base "$base_arg"

  # shellcheck disable=SC2034 # set by require_runner_deps, read by install_deps
  local prefix_bin="" skip_install=0
  if deps_installed; then
    skip_install=1
    deps_prefix=""
  fi
  require_runner_deps

  local mutate_ranges=()
  collect_mutate_ranges "refs/remotes/$base"

  if [ ${#mutate_ranges[@]} -eq 0 ]; then
    if [ "$json" = 1 ]; then
      empty_mutation_json false
    else
      echo "th-review: no JS/TS lines to mutate" >&2
    fi
    return 0
  fi

  local matched_cfgs=() matched_ranges=() group_cfgs=()
  group_ranges_by_config

  local log_file="$pr_dir/mutation.log"
  local wrapper_file="$pr_dir/stryker.config.mjs"
  local mutation_file="$pr_dir/mutation.json"
  local install_cmd=""
  [ "$skip_install" = 1 ] || install_cmd="${deps_prefix:+$deps_prefix }$pm ${sub[*]}"

  local mutate_env=() mutate_args=() mutate_cmd=""
  if [ -f "$pr_code_dir/nx.json" ]; then
    mutate_env=(NX_NO_CLOUD=true NX_DAEMON=false)
  fi

  local cfg j path mutate_spec
  local candidate_files=() dry_cmds=() cfg_files=()

  if [ "$yes" = 0 ]; then
    for cfg in "${group_cfgs[@]}"; do
      collect_cfg_entries "$cfg"
      candidate_files+=("${cfg_files[@]}")
      build_stryker_cmd "$wrapper_file" "$mutate_spec"
      dry_cmds+=("$mutate_cmd")
    done

    if [ "$json" = 1 ]; then
      local dry_cmds_json mutated_json
      dry_cmds_json="$(printf '%s\n' "${dry_cmds[@]}" | jq -R . | jq -s .)"
      mutated_json="$(printf '%s\n' "${candidate_files[@]}" | jq -R . | jq -s .)"
      jq -n \
        --arg install "$install_cmd" \
        --argjson mutate "$dry_cmds_json" \
        --arg log "$log_file" \
        --argjson mutated "$mutated_json" \
        '{dry_run: true, install: (if $install == "" then null else $install end), mutate: $mutate, log: $log, mutated: $mutated}'
    else
      {
        echo "th-review: dry-run (pass --yes to run the PR's code)"
        if [ "$skip_install" = 1 ]; then
          echo "  install: skipped (dependencies unchanged)"
        else
          echo "  install: $install_cmd"
        fi
        for mutate_cmd in "${dry_cmds[@]}"; do
          echo "  mutate:  $mutate_cmd"
        done
        echo "  log:     $log_file"
      } >&2
    fi
    return 0
  fi

  command -v node >/dev/null || die 3 "missing dependency: node"
  node -e 'process.exit(typeof require("node:path").matchesGlob === "function" ? 0 : 1)' >/dev/null 2>&1 \
    || die 3 "node >= 22.5 is required (path.matchesGlob)"

  rm -f "$mutation_file"
  # shellcheck disable=SC2034 # read by run_with_deadline and install_deps in lib.sh
  local run_deadline=0 run_timed_out=0 timed_out_json=false
  if [ "$timeout_s" -gt 0 ]; then
    # shellcheck disable=SC2034 # read by run_with_deadline in lib.sh
    run_deadline=$((SECONDS + timeout_s))
  fi
  install_deps "$log_file"

  { [ -f "$pr_code_dir/node_modules/.bin/stryker" ] && [ -x "$pr_code_dir/node_modules/.bin/stryker" ]; } || die 4 "stryker is not installed in this repo (node_modules/.bin/stryker)"

  _mutate_tmp_dir="$pr_code_dir/.stryker-tmp"
  _mutate_reports_dir="$(mktemp -d "${TMPDIR:-/tmp}/th-mutate.XXXXXX")" || die 1 "cannot create temporary directory"
  # absolute: node reads its files after run_with_deadline cds into code/
  _mutate_reports_dir="$(cd -P -- "$_mutate_reports_dir" && pwd)" || die 1 "cannot resolve temporary directory"
  trap '_cleanup_mutate_tmp' EXIT
  trap '_cleanup_mutate_tmp; exit 130' INT
  trap '_cleanup_mutate_tmp; exit 143' TERM

  local kept_files=() dropped_files=() executed_files=() report_files=()
  local dropped_list keep stryker_rc run_idx=0 kf tmp_report

  for cfg in "${group_cfgs[@]}"; do
    collect_cfg_entries "$cfg"

    filter_files_by_config_mutate "$cfg" "${cfg_files[@]}"
    if [ "$run_timed_out" = 1 ]; then
      echo "th-review: stryker timed out after ${timeout_s}s; log: $log_file" >&2
      timed_out_json=true
      break
    fi
    if [ ${#dropped_files[@]} -gt 0 ]; then
      dropped_list=""
      for path in "${dropped_files[@]}"; do
        dropped_list="${dropped_list:+$dropped_list, }$path"
      done
      echo "th-review: warning: outside the mutate patterns of ${cfg#"$pr_code_dir/"}: $dropped_list" >&2
    fi
    [ ${#kept_files[@]} -gt 0 ] || continue

    mutate_spec=""
    for ((j = 0; j < ${#matched_cfgs[@]}; j++)); do
      [ "${matched_cfgs[$j]}" = "$cfg" ] || continue
      path="${matched_ranges[$j]%:*}"
      keep=0
      for kf in "${kept_files[@]}"; do
        if [ "$path" = "$kf" ]; then
          keep=1
          break
        fi
      done
      [ "$keep" = 1 ] && mutate_spec="${mutate_spec:+$mutate_spec,}${matched_ranges[$j]}"
    done

    build_stryker_cmd "$wrapper_file" "$mutate_spec"
    write_stryker_wrapper "$wrapper_file" "$cfg"

    stryker_rc=0
    run_timed_out=0
    echo "th-review: running stryker ($mutate_cmd)" >&2
    if [ ${#mutate_env[@]} -gt 0 ]; then
      run_with_deadline "$log_file" env "${mutate_env[@]}" "${mutate_args[@]}" || stryker_rc=$?
    else
      run_with_deadline "$log_file" "${mutate_args[@]}" || stryker_rc=$?
    fi

    if [ "$run_timed_out" = 1 ]; then
      rm -f "$mutation_file"
      echo "th-review: stryker timed out after ${timeout_s}s; log: $log_file" >&2
      timed_out_json=true
      break
    fi

    if [ "$stryker_rc" -ne 0 ] || [ ! -f "$mutation_file" ] || [ ! -r "$mutation_file" ] || ! jq -e 'type == "object"' "$mutation_file" >/dev/null 2>&1; then
      rm -f "$mutation_file"
      tail -n 20 "$log_file" >&2 || true
      die 1 "stryker failed (exit $stryker_rc); see $log_file"
    fi

    run_idx=$((run_idx + 1))
    tmp_report="$_mutate_reports_dir/$run_idx.json"
    { cp "$mutation_file" "$tmp_report" && rm -f "$mutation_file"; } || { rm -f "$mutation_file"; die 1 "failed to save mutation report"; }
    report_files+=("$tmp_report")
    executed_files+=("${kept_files[@]}")
  done

  if [ ${#executed_files[@]} -eq 0 ]; then
    _cleanup_mutate_tmp
    _mutate_tmp_dir=""
    _mutate_reports_dir=""
    trap - EXIT INT TERM

    warn_new_files "install or stryker"
    local empty_summary
    empty_summary="$(empty_mutation_json "$timed_out_json")"
    emit_mutation_summary "$empty_summary" "$json" "$log_file"
    return 0
  fi

  local merged_tmp
  merged_tmp="$(mktemp "${mutation_file}.XXXXXX")" || die 1 "cannot create temporary file for mutation.json"
  if ! jq -s '(.[0] // {}) + {files: (map(.files // {}) | add // {})} + (if any(.[]; has("testFiles")) then {testFiles: (map(.testFiles // {}) | add // {})} else {} end)' "${report_files[@]}" > "$merged_tmp"; then
    rm -f "$merged_tmp"
    die 1 "failed to merge mutation reports"
  fi
  mv -f "$merged_tmp" "$mutation_file" || { rm -f "$merged_tmp"; die 1 "cannot replace $mutation_file"; }

  _cleanup_mutate_tmp
  _mutate_tmp_dir=""
  _mutate_reports_dir=""
  trap - EXIT INT TERM

  local executed_mutated_json summary_json
  executed_mutated_json="$(printf '%s\n' "${executed_files[@]}" | jq -R . | jq -s .)"
  summary_json="$(summarize_mutation_json "$mutation_file" "$pr_code_dir/" "$executed_mutated_json" "$timed_out_json")" || die 1 "failed to parse $mutation_file"

  warn_new_files "install or stryker"
  emit_mutation_summary "$summary_json" "$json" "$log_file"
}
