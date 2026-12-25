#!/usr/bin/env bash
# semgrep-typescript.sh — Semgrep SAST for TypeScript/JavaScript (p/typescript)
# Stage: pre-commit | Mode: scan ONLY staged ts/tsx/js/jsx files
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# The shared helper path is resolved from SCRIPT_DIR at runtime.
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/common.sh"

run_staged_snapshot "$@"

require_tool "semgrep" || exit 0

export PYTHONUTF8=1
export SEMGREP_SEND_METRICS=off

read_nul_paths files get_staged_files ts tsx js jsx
# read_nul_paths populates files by name.
# shellcheck disable=SC2154
if [[ ${#files[@]} -eq 0 ]]; then
    hook_log "PASS: No TypeScript/JavaScript files staged"
    exit 0
fi

ruleset="${SEMGREP_RULESET_TYPESCRIPT:-p/typescript}"

start_timer
hook_log "Scanning... (${#files[@]} TS/JS files, ${ruleset})"

tmpjson="$(mktemp)"
trap 'rm -f "${tmpjson}"' EXIT
semgrep_cmd=("$SCAN_TOOL" scan --config "${ruleset}" --metrics off --json --output "${tmpjson}")
[[ $# -gt 0 ]] && semgrep_cmd+=("$@")
semgrep_cmd+=(-- "${files[@]}")

set +e
"${semgrep_cmd[@]}" >/dev/null 2>&1
sg_exit=$?
set -e

duration_ms="$(stop_timer)"

if [[ ${sg_exit} -gt 1 ]]; then
    handle_exit_code ${sg_exit} || exit 1
    hook_log "SKIPPED: scanner error allowed by SCAN_ALLOW_TOOL_ERRORS=1; this is not a clean scan"
    write_scan_json "$(build_pass_json "semgrep-typescript" "." "${duration_ms}")"
    exit 0
fi

counts="$(count_semgrep_severities "${tmpjson}")" || { hook_error "Invalid scanner report"; exit 1; }
read -r high medium low total <<< "$counts"
if [[ "${total:-0}" -eq 0 ]]; then
    hook_log "PASS: No findings (${duration_ms}ms)"
    write_scan_json "$(build_pass_json "semgrep-typescript" "." "${duration_ms}")"
    exit 0
else
    print_semgrep_findings "${tmpjson}"
    hook_log "FAIL: $(format_summary 0 "${high}" "${medium}" "${low}")"
    write_scan_json "$(build_findings_json "semgrep-typescript" "." "${duration_ms}" "[]" 0 "${high}" "${medium}" "${low}")"
    exit 1
fi
