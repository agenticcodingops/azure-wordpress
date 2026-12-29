#!/usr/bin/env bash
# semgrep-csharp.sh — Semgrep SAST for C# (p/csharp ruleset)
# Stage: pre-commit | Mode: scan ONLY staged .cs files | native, no network
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# The shared helper path is resolved from SCRIPT_DIR at runtime.
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/common.sh"

run_staged_snapshot "$@"

require_tool "semgrep" || exit 0

# Native path (Fall-2025) + UTF-8 so Semgrep runs without WSL on Windows.
export PYTHONUTF8=1
export SEMGREP_SEND_METRICS=off

read_nul_paths files get_semgrep_staged_files csharp cs
# read_nul_paths populates files by name.
# shellcheck disable=SC2154
if [[ ${#files[@]} -eq 0 ]]; then
    if [[ "$SEMGREP_EXCLUDED" -gt 0 ]]; then
        hook_log "SKIPPED: every staged C# file is excluded; nothing was scanned"
        exit 0
    fi
    hook_log "PASS: No C# files staged"
    exit 0
fi

# Ruleset is overridable (tests/consumers); defaults to the registry pack.
ruleset="${SEMGREP_RULESET_CSHARP:-p/csharp}"

start_timer
hook_log "Scanning... (${#files[@]} C# files, ${ruleset})"

# Single --json run: gives accurate per-severity counts (no --error needed; semgrep
# exits non-zero only on its OWN errors, which block unless SCAN_ALLOW_TOOL_ERRORS=1).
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
    # Semgrep itself failed: blocks unless SCAN_ALLOW_TOOL_ERRORS=1
    handle_exit_code ${sg_exit} || exit 1
    hook_log "SKIPPED: scanner error allowed by SCAN_ALLOW_TOOL_ERRORS=1; this is not a clean scan"
    write_scan_json "$(build_pass_json "semgrep-csharp" "." "${duration_ms}")"
    exit 0
fi

counts="$(count_semgrep_severities "${tmpjson}")" || { hook_error "Invalid scanner report"; exit 1; }
read -r high medium low total warnings <<< "$counts"
if [[ ${sg_exit} -ne 0 && "${total:-0}" -eq 0 ]]; then
    hook_error "Semgrep exited ${sg_exit} with no finding; scan incomplete"
    exit 1
fi
if [[ "${total:-0}" -eq 0 ]]; then
    hook_log "PASS: No findings (${duration_ms}ms)$(semgrep_scan_note "${warnings}")"
    write_scan_json "$(build_pass_json "semgrep-csharp" "." "${duration_ms}")"
    exit 0
else
    print_semgrep_findings "${tmpjson}"
    hook_log "FAIL: $(format_summary 0 "${high}" "${medium}" "${low}")"
    write_scan_json "$(build_findings_json "semgrep-csharp" "." "${duration_ms}" "[]" 0 "${high}" "${medium}" "${low}")"
    exit 1
fi
