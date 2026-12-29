---
name: reproduce-ci
description: "Use to reproduce CI checks locally at the pinned versions, or to set up or debug the local lefthook scanning hooks."
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../../CLAUDE.md) or the files its index lists.

## Reproducing CI Locally

Pin to the exact versions CI uses, or results diverge:

```bash
# Terraform 1.17.2 — TERRAFORM_VERSION in validate.yml. Check the binary first: a different
# terraform earlier on PATH gives different results. Verify a download against
# https://releases.hashicorp.com/terraform/1.17.2/terraform_1.17.2_SHA256SUMS.
terraform version            # must print v1.17.2

# Format — the same command CI runs, from the repo root
terraform fmt -recursive -check -diff

# Clean-room validate — mirrors CI, which has no lock file
rm -rf modules/*/.terraform modules/*/.terraform.lock.hcl
for m in modules/*/; do (cd "$m" && terraform init -backend=false >/dev/null && terraform validate); done
rm -rf modules/*/.terraform modules/*/.terraform.lock.hcl   # leave none behind (see terraform-docs)
# CI runs the same init and validate a second time on the consumer's version
# (TERRAFORM_VERSION_CONSUMER in validate.yml, 1.9.8 today) and a third time on the floor
# (TERRAFORM_VERSION_FLOOR, 1.6.6 today). Repeat the loop with each binary: a module should pass on
# all three. Both of the first two CI jobs also run the suites (scripts/tests/run_module_suite.sh);
# the floor job does not. "Local CI parity" has the three-binary loop.
# The "Validate on OpenTofu" job runs init and validate only; it works on a copy:
#   TOFU=<path-to-tofu> bash scripts/tests/validate_opentofu.sh

# Checkov — the Checkov job runs 3.4.17, from `runs.image` in the action.yml of the
# bridgecrewio/checkov-action tag validate.yml pins (v12.3153.0 today). Tags can move and the
# dependency-update bot bumps this one: re-read action.yml rather than trusting this number.
#   gh api 'repos/bridgecrewio/checkov-action/contents/action.yml?ref=<tag-from-validate.yml>' \
#     --jq '.content' | base64 -d | grep image:
# Install the pinned CLI with a suffix for parity. Push hooks additionally need a trusted checkov executable on PATH.
pipx install --suffix=@3417 checkov==3.4.17
# The skip list is read from validate.yml, so it cannot drift from what CI skips;
# inline #checkov:skip comments on a resource apply on their own.
# The render setting mirrors validate.yml's env (see Static Analysis Constraints).
RENDER_EDGES_DUPLICATE_ITER_COUNT=50 checkov@3417 -d . --framework terraform -o json \
  --skip-check "$(sed -n 's/^ *skip_check: *\([^[:space:]]*\).*/\1/p' .github/workflows/validate.yml)"
# Drop --quiet when comparing before/after: it hides PASSED and UNKNOWN, which is
# exactly the signal you need (see Static Analysis Constraints).

# terraform-docs 0.20.0 — the version terraform-docs/gh-actions@v1.4.1 bundles.
# Regeneration is idempotent; an untouched module must produce a zero diff.

# Trivy at the pre-commit hook's severity
trivy config . --severity CRITICAL --skip-dirs .terraform
```

Local hooks run via **lefthook**, entered through `.githooks/` (`sh .githooks/install.sh` sets `core.hooksPath`). The metadata guard forwards the complete push transaction to `lefthook run --no-auto-install`; do not replace these hooks or run `lefthook install`.

Shell hooks require **Bash 4.4 or newer** and report that minimum at startup when the shell is unsupported. On macOS, install a supported Bash and put it first on PATH. Windows report publication retries access-denied errors within the existing retry limit; path-safety failures stop immediately.

The vendored v3.2.0 hooks require **Python 3.11 or newer**, PyYAML and jsonschema. Install the dependencies with `python -m pip install PyYAML==6.0.3 jsonschema==4.26.0`. Pre-commit validates the exact staged `scan-config.yaml`, even when the worktree differs. Pre-commit security scanners read staged index blobs; pre-push scanners read pushed object tips and their changed paths. SQLFluff still reads the working tree. Checkov configuration accepts only passive keys. Python and every scanner must resolve outside both the scanned and consumer checkouts; repository-local paths are refused even with `SCAN_ALLOW_TOOL_ERRORS=1`. Trusted executable configuration must resolve outside the checkout; Semgrep ruleset overrides may be registry references, staged files inside the checkout, or external paths. Pre-push uses one stdin reader to scan files changed by each pushed ref with Checkov and tflint. New refs compare with the destination remote default and fallback commit selection counts only that destination's remote-tracking refs; keep those refs current. Checkov scans selected files only; tflint retains the full immutable tree for context and filters findings to selected files. Uncommitted files and index contents cannot replace those bytes. Missing tools, invalid configuration, missing policies and unsafe tree entries now block scans. From v3.1.5 the PowerShell hooks that run on Windows also block when a scanner crashes or reports no exit code, so a broken local Trivy, Checkov or tflint install stops the commit or push until it is fixed.

Push snapshots require the tracked `.scanning/configs/.checkov.yaml`. Its exclusions mirror `validate.yml`'s single canonical `skip_check` list, and the settings job in `terraform-scan.yml` fails if they drift. The validation job also consumes this policy. When changing the canonical list, regenerate the mirror in the same change. `RENDER_EDGES_DUPLICATE_ITER_COUNT=50` must also be set locally for CI parity.

Provision tflint's reviewed `.hcl` configuration and plugin cache **outside this checkout**, then set absolute `SCAN_TFLINT_CONFIG` and `SCAN_TFLINT_PLUGIN_DIR` paths. The hook refuses repository-local executable configuration and failed plugin initialization. Copy `configs/azure/.tflint.hcl` from the pinned scanning release as an operator setup step; remove any `plugin_dir` setting before using it.

Use `global.local_hooks_enabled: false` only for intentional local work; push scans read it from each pushed object and staged configuration validation still runs. Do not commit this off-switch as part of a migration. `LEFTHOOK=0 git push` skips local scanners for an explicitly reported exception while retaining the metadata guard; CI remains authoritative. CI's shared scanning jobs and the local configuration-validation job explicitly select Python 3.11.

Module tests live in `modules/*/test-suites/` (see "Verifying a Change Without Azure Credentials"
above); shell and workflow regression tests live in `scripts/tests/`. Operational
runbooks are in `docs/operations/`.
