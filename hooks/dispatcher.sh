#!/usr/bin/env bash
# dispatcher.sh — OS-detecting dispatcher for pre-commit hooks
# Routes to .sh (Unix) or .ps1 (Windows) based on OS detection
# Usage: bash hooks/dispatcher.sh <hook-id> [args...]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

HOOK_ID="${1:?Error: hook-id argument is required}"
shift

# Export environment variables for hook scripts
export SCAN_HOOK_ID="${HOOK_ID}"
export SCAN_VERBOSE="${SCAN_VERBOSE:-0}"
export SCAN_CONFIG_DIR="${SCAN_CONFIG_DIR:-.scanning/configs}"

# One stdin consumer fans the complete transaction out to every push scanner.
if [[ "$HOOK_ID" == pre-push ]]; then
    # The shared helper path is resolved from SCRIPT_DIR at runtime.
    # shellcheck disable=SC1091
    source "${SCRIPT_DIR}/lib/common.sh"
    PY="$(find_python)" || { echo 'Python is required for push snapshots' >&2; exit 1; }
    exec "$PY" -E -P "${SCRIPT_DIR}/pre-push.py" --stdin-from-git "$@"
fi

# ---------------------------------------------------------------------------
# Global kill-switch. If scan-config.yaml sets `local_hooks_enabled: false`, skip
# pre-commit scanner hooks here (CI scanning via the reusable workflows
# is unaffected). Push hooks read this switch from each pushed object; staged
# config validation always runs. Only an explicit `false` disables; a missing key keeps
# scanning on. Lets you pause local scanning during in-progress work without
# uninstalling lefthook: set `global.local_hooks_enabled: false` (or top-level
# `local_hooks_enabled: false`) in scan-config.yaml to disable, remove it to re-enable.
# Honour the SCAN_CONFIG_FILE override; otherwise resolve against the repo root so
# the toggle works regardless of the hook's current working directory.
# ---------------------------------------------------------------------------
SCAN_CONFIG_FILE="${SCAN_CONFIG_FILE:-${REPO_ROOT}/scan-config.yaml}"
# Share the push scanner IDs with the transaction adapter. The manifest parity
# test requires this list to match every pre-push hook in .pre-commit-hooks.yaml.
if [[ "$HOOK_ID" != validate-scan-config ]] && \
   ! grep -Fxq -- "$HOOK_ID" "${SCRIPT_DIR}/lib/push-hook-ids.txt" && \
   [ -f "${SCAN_CONFIG_FILE}" ] && \
   grep -qE '^[[:space:]]*local_hooks_enabled:[[:space:]]*false([[:space:]]|#|$)' "${SCAN_CONFIG_FILE}" 2>/dev/null; then
    echo "[${HOOK_ID}] local scanning disabled (scan-config.yaml: local_hooks_enabled: false) — skipping"
    exit 0
fi

# OS detection and routing
case "${OSTYPE:-}" in
    msys*|cygwin*|mingw*|win*)
        # Windows — prefer PowerShell if available
        if command -v pwsh >/dev/null 2>&1; then
            exec pwsh -NoProfile -ExecutionPolicy Bypass -File "${SCRIPT_DIR}/${HOOK_ID}.ps1" "$@"
        elif command -v powershell >/dev/null 2>&1; then
            exec powershell -NoProfile -ExecutionPolicy Bypass -File "${SCRIPT_DIR}/${HOOK_ID}.ps1" "$@"
        else
            # Fallback to bash on Windows if no PowerShell
            exec "$BASH" "${SCRIPT_DIR}/${HOOK_ID}.sh" "$@"
        fi
        ;;
    *)
        # Unix (Linux, macOS, etc.)
        exec "$BASH" "${SCRIPT_DIR}/${HOOK_ID}.sh" "$@"
        ;;
esac
