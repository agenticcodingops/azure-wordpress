# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**AI attribution policy: read [AGENTS.md](AGENTS.md) first.** No AI assistant as a commit
author, committer or co-author, and no AI `Co-authored-by` line or "Generated with <AI>" byline in
PR text, issues or comments. Naming tools, models and files anywhere else is fine. Every local
commit is authored and committed by the configured git identity; never `--no-verify`. Run
`sh .githooks/install.sh` once per clone.

## Merge and apply authority

Set by the maintainer, 2026-12-04:

- Claude may merge Terraform changes and apply to dev. Dev means nonprod.
- Agents may merge low-risk changes. Claude judges what is low-risk.
- Production stays with the maintainer.

## Reference index

Detail lives outside this file. A rule file loads by itself when a matching file is read; read it
yourself when the task needs it and no matching file has been opened. A tool that does not load
`.claude/` should open these files directly.

| Read | When |
| --- | --- |
| [ci-pipeline](.claude/rules/ci-pipeline.md) | workflows, required checks, the shared scan |
| [review-workflow](.claude/rules/review-workflow.md) | the automated review workflows and their comment guard |
| [commit-guard](.claude/rules/commit-guard.md) | commit hooks, author rules, branch protection |
| [terraform-modules](.claude/rules/terraform-modules.md) | provider pins, Azure Verified Modules, network posture, composition |
| [static-analysis](.claude/rules/static-analysis.md) | Checkov and Trivy results, inline skips |
| [landing-prs](.claude/skills/landing-prs/SKILL.md) | stacking, merging, squashing, release notes |
| [verify-terraform-offline](.claude/skills/verify-terraform-offline/SKILL.md) | testing a module without Azure credentials |
| [reproduce-ci](.claude/skills/reproduce-ci/SKILL.md) | pinned local CI, scanning hooks |

## Project Overview

Reusable Terraform modules for deploying WordPress on Azure. CI tests Terraform; with OpenTofu it runs only `init` and `validate`. A consumer repository calls the composition module at `modules/wordpress-site`, which orchestrates 10 sub-modules in a two-layer dependency model.

## Commands

```bash
# Format. CI formats with Terraform 1.17.2 (`TERRAFORM_VERSION` in validate.yml); use the same binary
terraform fmt -recursive -check -diff
terraform fmt -recursive

# Validate a module (must init first, no backend needed). CI validates on 1.17.2, on the consumer's
# 1.9.8 (`TERRAFORM_VERSION_CONSUMER`) and on the floor 1.6.6 (`TERRAFORM_VERSION_FLOOR`); a module
# should pass on all three
cd modules/<module> && terraform init -backend=false && terraform validate

# Security scan
trivy config . --severity HIGH,CRITICAL

# Compliance scan. Checkov is deliberately NOT on PATH here (it would arm a dormant
# pre-push hook) — see "Reproducing CI Locally" for the pinned, suffixed invocation.
checkov -d . --framework terraform --quiet

# Regenerate a module's README (CI enforces fail-on-diff)
terraform-docs markdown table --indent 2 --output-mode inject --output-file README.md \
  --output-template '<!-- BEGIN_TF_DOCS -->
{{ .Content }}
<!-- END_TF_DOCS -->' modules/<module>
```

## Local CI parity

Run these before pushing. They are what CI runs on a pull request, at the same versions.

```bash
set -euo pipefail   # stop at the first failed check
# validate.yml "Terraform Version" and "Format Check": Terraform 1.17.2 exactly, as the workflow asserts
terraform version | grep -q '^Terraform v1.17.2$' || { echo 'CI formats with Terraform 1.17.2; install that binary'; exit 1; }
terraform fmt -recursive -check -diff

# validate.yml "Validate" (Terraform 1.17.2), "Validate on consumer Terraform" (the consumer's
# version, TERRAFORM_VERSION_CONSUMER in validate.yml) and "Validate on floor Terraform"
# (TERRAFORM_VERSION_FLOOR): init and validate each module with all three, and run the suites with
# the first two. TF_CONSUMER and TF_FLOOR are the paths of the other two binaries.
TF_CONSUMER_VERSION=1.9.8
TF_FLOOR_VERSION=1.6.6
"${TF_CONSUMER:?set TF_CONSUMER to the path of the consumer-version terraform binary}" version | grep -Fqx "Terraform v${TF_CONSUMER_VERSION}" || { echo "TF_CONSUMER must be Terraform ${TF_CONSUMER_VERSION}"; exit 1; }
"${TF_FLOOR:?set TF_FLOOR to the path of the floor-version terraform binary}" version | grep -Fqx "Terraform v${TF_FLOOR_VERSION}" || { echo "TF_FLOOR must be Terraform ${TF_FLOOR_VERSION}"; exit 1; }
for tf in terraform "$TF_CONSUMER" "$TF_FLOOR"; do
  for m in modules/wordpress-site modules/shared-infrastructure modules/app-service modules/database modules/storage modules/key-vault modules/networking modules/dns-zones modules/cloudflare modules/front-door modules/monitoring; do
    "$tf" -chdir="$m" init -backend=false && "$tf" -chdir="$m" validate || exit 1
    # mock_provider needs Terraform 1.7 or later, so the floor binary runs no suite
    if [ "$tf" != "$TF_FLOOR" ]; then
      TERRAFORM="$tf" bash scripts/tests/run_module_suite.sh "$m" || exit 1
    fi
  done
  # leave nothing behind: lock files make terraform-docs resolve providers differently from CI
  rm -rf modules/*/.terraform modules/*/.terraform.lock.hcl
done

# validate.yml "Validate on OpenTofu": init and validate only, on a temporary copy. TOFU is the path of a tofu
# binary; CI runs it on OPENTOFU_VERSION and on OPENTOFU_VERSION_FLOOR. Most suites do not pass on OpenTofu.
TOFU="${TOFU:?set TOFU to the path of a tofu binary}" bash scripts/tests/validate_opentofu.sh

# validate.yml "Checkov": Checkov 3.4.15 (bridgecrewio/checkov-action v12.3151.0), as the suffixed install this file prescribes (keep plain checkov off PATH)
RENDER_EDGES_DUPLICATE_ITER_COUNT=50 checkov@3415 -d . --framework terraform --quiet --skip-check CKV_TF_1,CKV_TF_2,CKV_AZURE_225,CKV_AZURE_13,CKV_AZURE_88,CKV_AZURE_222,CKV_AZURE_17,CKV_AZURE_94,CKV_AZURE_189,CKV_AZURE_109,CKV_AZURE_41,CKV_AZURE_211,CKV_AZURE_212,CKV_AZURE_206,CKV_AZURE_33,CKV_AZURE_59,CKV_AZURE_34,CKV2_AZURE_32,CKV2_AZURE_56,CKV2_AZURE_21,CKV2_AZURE_40,CKV2_AZURE_33,CKV2_AZURE_1

# validate.yml "Documentation": terraform-docs 0.20.0 (terraform-docs/gh-actions v1.4.1), fail-on-diff
for m in modules/wordpress-site modules/shared-infrastructure modules/app-service modules/database modules/storage modules/key-vault modules/networking modules/dns-zones modules/cloudflare modules/front-door modules/monitoring; do
  terraform-docs markdown table --indent 2 --output-mode inject --output-file README.md --output-check "$m" || exit 1
done
```

On Windows the checkout is CRLF. Run the commands on an LF copy: `tmp=$(mktemp -d) && git -c core.autocrlf=false archive HEAD | tar -x -C "$tmp" && cd "$tmp"` (`git archive` applies the checkout-time line-ending conversion unless told not to, and it copies the last commit only, so commit what you want checked first). A command that needs the git index (`git ls-files`, `git diff`) runs in the checkout itself, not in the copy. Where a tool reads a single file, strip `\r` with `sed 's/\r$//'`.

terraform-docs --output-check fails on the default branch when measured on a Windows machine on 2026-10-11 because modules/wordpress-site/README.md is out of date.

- semgrep.yml: runs in CI only: `semgrep ci` needs SEMGREP_APP_TOKEN (semgrep 1.185.0).
- terraform-scan.yml: runs in CI only: the shared scan workflow at v3.1.7 (Trivy IaC, Checkov, tflint) uploads SARIF.
- validate.yml "Required guards": its verdict runs in CI only, because it reads the other jobs' results and the Commit Hygiene run. Its tests run anywhere, the polling tests on Linux only: `python3 -m unittest discover -s scripts/tests -p 'test_required_guards.py' -v` and `python3 -B scripts/tests/mutate_required_guards.py`.
- commit-hygiene.yml "Commit Metadata (push)" and "Commit Metadata (pull_request_target)": run in CI only: they read the event. The same checks are `.githooks/branding-guard.sh`, installed with `sh .githooks/install.sh`.
- the automated review workflows: runs in CI only: they post a review and need a token.

## Architecture

**Two-layer deployment model with explicit `depends_on`:**

```text
Layer 1 (Foundation):  networking → dns-zones
Layer 2 (Application): database, storage, key-vault → app-service → front-door/cloudflare
```

App Insights is created early (between layers) to break a circular dependency — its connection string must be in Key Vault before App Service is created.

**Composition module** (`modules/wordpress-site`) orchestrates everything. Consumers pass high-level objects (`database = {}`, `storage = {}`, `app_service = {}`) and the composition module fans out to sub-modules with environment-aware defaults.

**Environment-aware defaults** in the composition module (not the sub-modules):

- Production: 30-day backup retention, geo-redundant backup, GP_Standard_D2ds_v4 SKU, WAF Prevention mode, 90-day log retention, Key Vault purge protection on with 90-day soft-delete retention
- Nonprod: 7-day retention, no geo-redundancy, B_Standard_B2s SKU, WAF Detection mode, 30-day log retention, Key Vault purge protection off with 7-day soft-delete retention

These only fire for attributes whose `optional()` declaration carries **no default**, so
`null` reaches the `coalesce()` in `main.tf`. An `optional(number, 7)` would make the
environment branch unreachable — this was a real bug through v1.3.2, where every one of
these defaults was dead code. When adding an environment-aware default, leave the object
attribute's default off and select in the `*_config` local.

**Shared plan pattern:** Multiple sites share one App Service Plan via `app_service.use_shared_plan = true`. Azure requires the App Service and Plan to be in the same resource group, so the composition module switches to `shared_resource_group_name` when this is set.

**CDN provider pattern:** Single `cdn_provider` variable controls which CDN is active: `"cloudflare"`, `"azure_front_door"`, or `"direct"`. Only one is created. App Service matches the Front Door profile GUID in the `x_azure_fdid` header of the app and staging slot IP restrictions.

## Checkov skip_check Format

Use a single comma-separated string with NO spaces:

```yaml
skip_check: CKV_TF_1,CKV_TF_2,CKV_AZURE_225
```

Never use a `>-` folded scalar — a multi-line skip list is not reassembled the way you expect.

> **Corrected 2026-08-02.** This file previously claimed the action's entrypoint uses an
> unquoted `$INPUT_SKIP_CHECK` and word-splits. That is **not true of the pinned image**:
> `checkov 3.3.9`'s `github_action_resources/entrypoint.sh` (byte-identical in 3.3.19 and in 3.3.22,
> the image the Checkov job pins today) builds `declare -a CKV_ARGS` via
> an `add_csv` helper with every expansion quoted, splitting on comma only, and it even trims
> one leading/trailing space per token. Keep the no-spaces convention (it is harmless and
> portable), but do not reach for word splitting to explain a skip-list bug — it is not the
> mechanism.

## terraform-docs

All module READMEs use `<!-- BEGIN_TF_DOCS -->` / `<!-- END_TF_DOCS -->` markers. CI runs `terraform-docs/gh-actions@v1.4.1` (which bundles terraform-docs 0.20.0) with `fail-on-diff: true` across all 11 modules. After changing any variable, output, or resource, regenerate the README for that module.

Do NOT leave `.terraform/` or `.terraform.lock.hcl` in module directories when running terraform-docs — lock files cause provider versions to resolve differently than CI (which runs without `terraform init`).

**Stay on 0.20.0 until the action moves (measured 2026-11-13).** v1.4.1 is the action's latest release, and its default branch still builds from the 0.20.0 image, so CI cannot run a newer CLI through it. From 0.22.0 the delimiter row of every generated table is written with spaces (`| ---- | ---- |`, not `|------|------|`): 0.24.0 fails `--output-check` on all 11 unchanged READMEs, and the READMEs that 0.24.0 writes (56 delimiter rows changed across the 11 files, nothing else) fail the 0.20.0 check, which is the one CI runs. Moving means replacing the action step and regenerating the READMEs in the same change.

## Key Patterns

**WordPress container:** Uses `mcr.microsoft.com/appsvc/wordpress-debian-php`. This container expects `DATABASE_HOST`, `DATABASE_NAME`, `DATABASE_USERNAME`, `DATABASE_PASSWORD` env vars (NOT the standard `WORDPRESS_DB_*` names). The app-service module constructs these internally from its input variables.

**Secret management:** Database password generated via `random_password`, stored in Key Vault, referenced by App Service via `@Microsoft.KeyVault(SecretUri=...)`. Both production and staging slot managed identities get Key Vault Get/List access.

**Staging slots:** Only created on Standard (S\*) and Premium (P\*) SKUs. Detection: `can(regex("^(S|P)[0-9]", var.sku_name))` — an allow-list, so an unrecognised tier fails closed rather than erroring at apply. Free (F1) and Shared (D1) have no slots either, though `sku_name`'s validation regex already rejects them. The slot gets its own managed identity and auto-generated `WP_HOME`/`WP_SITEURL` pointing to the staging hostname.

**Naming convention:** `{resource-type}-{project_name}-{site_name}-{env_suffix}` where env_suffix is `np` (nonprod) or `prod` (production). Storage accounts: `sttr{site_abbrev}{env_suffix}` (alphanumeric only, 3-24 chars).

## Module Source Pinning

Examples and consumer repos use `?ref=v<VERSION>` for stability.

**Releases are cut by release-please, never by hand.** Merging a conventional commit to `main` makes release-please open a `chore(main): release X.Y.Z` PR; merging *that* PR creates the tag and GitHub Release. `fix:` bumps patch, `feat:` minor, `feat!:`/`BREAKING CHANGE:` major; `docs:`/`chore:` do not bump at all. Do not run `git tag` — it desyncs `.release-please-manifest.json` and `CHANGELOG.md`.

Update the `?ref=` references in README.md and examples/ to the version being released as part of the change itself, since release-please does not rewrite the examples.

## Replacement Hazards

`azurerm_mysql_flexible_server.geo_redundant_backup_enabled` is **ForceNew** — Azure can only choose geo-redundancy at creation. Changing it on an existing server produces a plan that destroys and recreates it, and `modules/database` sets `prevent_destroy = false`. Never change this default without an explicit migration note. `sku_name` is *not* ForceNew: tier changes (including General Purpose → Burstable) are an in-place resize with a 60–120s restart.

**Key Vault (v3.0.0) — the sharpest trap in the repo, because failure is an errored apply, not just data loss:**

- `purge_protection_enabled` is one-way. Azure permits `false → true` **in place**, but never `true → false`; the provider rejects disabling it during update. What a real plan shows is **UNKNOWN**. The asymmetry matters — hardening later is free.
- `soft_delete_retention_days` "can only be configured one time and cannot be updated"; the provider rejects a change during update. What a real plan shows is **UNKNOWN**.
- **Replacing the vault fails unless `key_vault_name_suffix` is bumped in the same change.** Terraform destroys before it creates; the old vault soft-deletes still holding its name, and azurerm's `recover_soft_deleted_key_vaults` **defaults to `true`**, so the create step *recovers the old vault* rather than creating one — with purge protection still on, which the new config then tries to disable. Azure refuses.
- A purge-protected soft-deleted vault locks its name for the full retention window against **everyone**: `az keyvault purge` returns `MethodNotAllowed` even for subscription Owner. No role or flag shortens it.
- Recovery restores a vault **in its original region**. Reusing a name while changing `location` silently strands Key Vault in the old region — a data-residency violation. Always bump `key_vault_name_suffix` when changing region.
- With purge protection *off*, none of this applies: `purge_soft_delete_on_destroy` (default `true`) purges on destroy and frees the name immediately.

**A CanNotDelete lock turns every replacement into a failed apply.** `lock` (or the older
`enable_resource_lock`) on `wordpress-site`, and `lock` on `shared-infrastructure`, block every DELETE in the
group, extension resources included. Any ForceNew change above, and any removal (a site, a slot, a v4.1.0
web test, alert or diagnostic setting), needs the lock removed in an earlier apply.

Vault names are capped at 24 chars — `kv-{site≤14}-{env}{suffix}` — so a long site name plus a 3-char suffix overflows.

**Deferred reads through a module-level `depends_on` (fixed for Key Vault in v4.0.2):**
- **The rule.** A data source whose value feeds an identity or ForceNew argument must not be read inside a module called
  with `depends_on`. Terraform defers that read to apply time whenever *any* instance has a pending change in a
  `depends_on` target — siblings in a `for_each` included, because it matches by configuration address. The dependent
  argument then goes unknown and forces replacement.
- **What went wrong through v4.0.1.** The Terraform policy's `object_id` came from `modules/key-vault`'s own
  `azurerm_client_config` read. A sibling site's removal, a tag or storage change, or a new Cloudflare IP range deferred
  that read, which planned a create-then-destroy replacement of `azurerm_key_vault_access_policy.terraform`. azurerm's
  create-time import check then refused it with "already exists" on every retry, as a consumer deploy showed.
- **The fix in v4.0.2.** `wordpress-site` reads the principal itself, in a scope with no `depends_on`, and passes it in as
  `deployer_object_id`/`deployer_tenant_id`.
  - `key-vault` keeps its own read, **without `count`**, only as the standalone fallback.
  - A `count` on a nullable input fails with "Invalid count argument" for any consumer that puts `depends_on` on the call.
  - Inside the composition that inner read may still print "will be read during apply". That line is harmless. What
    matters is that no `azurerm_key_vault_access_policy` is updated or replaced, and that
    `module.wordpress_sites[*].data.azurerm_client_config.current` is never deferred.
- **Still open.**
  - A consumer `depends_on` on the `wordpress-site` call defers the new read too, and brings the replacement back. Don't add one.
  - ~~`module "cloudflare"` has the same pattern (`depends_on = [module.app_service]`). Its rulesets' `zone_id` forces
    replacement, so fix it before enabling rulesets. The next minor release addresses it.~~ **Fixed in v4.1.0:** the
    `depends_on` is gone. The DNS records still wait for the web app through `origin_hostname` and the verification
    token, and the TXT record, `time_sleep` and hostname-binding chain is unchanged. A caller's `depends_on` on the
    site module still defers the zone lookup, which is one more reason not to add one.
  - An optional deployer-ID pass-through input is also planned for that release.

## Rules from the reference files

Copied word for word from the files in the index above, so they are always loaded. Read the named file for the reasons. "This" and "that" refer to the text there.

### CI

- Keep the three module lists in the workflow identical. Move `TERRAFORM_VERSION_CONSUMER` when the consumer moves, not when a new release appears.
- Required guards is a required check, so a red Review guard, Scan configuration or Commit Hygiene run blocks the merge button.
- Keep `if: always()` on the Required guards job: without it a failed need skips the job, and GitHub counts a skipped job as passing.
- Do not remove the event policy that allows `pull_request_target` while Required guards or `Commit Metadata (pull_request_target)` is a required check, because every merge would be blocked.
- Move the `uses:` pin and `scanning-repo-ref` together at v3.1.7: the setup job copies a helper from `scanning-repo-ref`, so a `uses:`-only bump fails it.
- Do not add a third skip-list source, and keep `skip_check` in the format "Checkov skip_check Format" requires: the job strips spaces and drops duplicates before it passes the list on, but the Checkov action's own handling of a folded block is what has misled before.
- `validate.yml` triggers **only on pushes and PRs targeting `main`**. A stacked PR (base = another feature branch) runs none of Format/Validate/Checkov/Documentation — only Semgrep and the reusable scan. Verify stacked work locally (below) and retarget to `main` before relying on CI.

### Review workflows

- **Do not edit `claude-code-review.yml` to test this.** The action verifies the workflow file is
  byte-identical to the copy on the default branch; any PR that touches it makes the action *skip*
  with "Workflow validation failed" and report **green** without reviewing anything. Several of this
  workflow's historical "successes" are exactly that — a skip, not a review.
- A green check with no comment can still mean "skipped" (see above) — check the PR for the
    review comment before treating it as a clean review.
- **Permission mode.** From action v1.0.276 sessions start in auto mode, where a classifier approves
  tool calls that no allow rule covers. Every measurement here ran in the earlier mode, so the review
  passes `--permission-mode default` (an unlisted call is denied) and `claude.yml` passes
  `--permission-mode acceptEdits` (edits run, other unlisted calls are denied). Remove either only
  after measuring the guard and the allow rules in auto mode.
- Do not loosen the word grammar without running the differential
  fuzz again: it feeds generated commands to the guard, then runs each accepted one in real bash with
  a stub `gh` and requires exactly one call with the predicted arguments (5,100 runs across
  six seeds, none differed; a copy with the backslash exclusion removed does differ).
- Use `Edit(path)`, never `Write(path)`: a `Write(path)`
  rule is never matched by the file permission checks, and an `Edit` rule covers the Write tool.
- If a review loses a tool it needs, add it to
    `NO_IO` in the guard and to the test table; do not widen the matcher back to a list.
- **The plugin is pinned to a commit (#188).** The claude-code marketplace resolved `code-review`
    from `anthropics/claude-plugins-official` at `main`, which changed the plugin on 2026-10-26 with no
    action bump. The "Fetch the pinned review plugin" step now fetches one commit (`PLUGIN_COMMIT`),
    checks HEAD against it, and writes a one-plugin local marketplace, `review-plugin-pinned`, under
    `$RUNNER_TEMP`. It cannot reuse the upstream marketplace name: CLI 2.1.325 reserves
    `claude-plugins-official` for its GitHub source and refuses it from a local path. The plugin keeps
    its name, so the command and the guard's `Skill` allowance are unchanged. The pin-freshness
    manifest cannot track this pin (the repository has no tags, and the manifest has no commit
    source), so move it by hand: read the new `commands/code-review.md` against the POSTING RULES and
    the guard, then measure a real review.
- `scripts/tests/mutate_review_guard.py`, in the same job, proves that: each row puts one known bug into a
  copy of the workflow and fails unless a named test goes red. When a review finds a gap in the test, add its
  row there. The test's copies in other repositories are identical, so change them together.
- Re-measure with that probe before loosening the guard or
  bumping the action pin: a PR that edits the workflow cannot be reviewed by it, so the next review
  after a bump is the first proof it still posts.

### Commits, hooks and branch protection

- **The PR check cannot be weakened from inside the PR.** It runs on `pull_request_target`, which
  takes the workflow and the guard from `main` and reads the PR's commits and body only as
  data. Two consequences: a PR that edits any of those files is judged by
  `main`'s version until it merges, and the PR that introduced the workflow had no PR check at all
  (only the advisory push run). Never add a step to that workflow that checks out or executes the
  PR head — under `pull_request_target` that is the classic privileged-checkout hole.
- **The PR check needs an Actions policy.** Since 2026-12-02 GitHub blocks `pull_request_target` in public
  repositories by default. An Actions event policy in this repository, limited to
  `.github/workflows/commit-hygiene.yml`, allows it (since 2026-12-26). The policy is an allowlist, so it
  names `push` too: that workflow runs on both events. Without the policy the PR check ends in
  `startup_failure` with no jobs and posts no check, and the `Required guards` job in `validate.yml` turns
  red. Do not switch the trigger to `pull_request` to get it running: that would judge a PR with the PR's
  own copy of the guard.
- **Each event has its own check name.** The PR check is `Commit Metadata (pull_request_target)` and the
  push run is `Commit Metadata (push)`. Never require the push name: that run judges a branch with the
  branch's own copy. Never add a job-level `if:` either: a skipped job would post the PR check's name as
  passing.
- **Branch protection is what closes direct pushes to `main` — keep it on.**
- Do not add the scan's Snyk IaC Scan (Optional), Upload SARIF, Upload Metrics or PR Comment jobs: they are optional or only report results, so they are not gates.
- If
  bypass actors are ever added, use **pull request** mode only — `always` reopens direct pushes.
- **Branches cut before the guard fail it.** Their commits carry the old AI attribution
  trailers (`feat/scm-network-posture` has four). They fail Commit Hygiene until reworded.

  **Hooks vanish on those same branches.** `core.hooksPath` is per clone, not per branch. Check
  out a branch without `.githooks/` and git runs **no** hooks — not the guard, not lefthook —
  silently. Merge `main` into it before committing there. Do not unset `core.hooksPath` to get
  lefthook back: that trades the metadata guard for the scanners, and AGENTS.md forbids it.
- Local hooks run via **lefthook**, entered through `.githooks/` (`sh .githooks/install.sh` sets `core.hooksPath`). The metadata guard forwards the complete push transaction to `lefthook run --no-auto-install`; do not replace these hooks or run `lefthook install`.
- Use `global.local_hooks_enabled: false` only for intentional local work; push scans read it from each pushed object and staged configuration validation still runs. Do not commit this off-switch as part of a migration.

### Landing and releases

- **Do not stack PRs in this repo.**
- **Instead:** target `main` directly, one PR at a time; merge each fully and let release-please
  settle before opening the next.
- **A release-unit PR that was squash-merged anyway** reaches the changelog as a single PR-title entry.
  Recover per-unit entries before merging the release PR:

  - Append a `BEGIN_COMMIT_OVERRIDE` ... `END_COMMIT_OVERRIDE` block to the merged PR's body.
  - Inside it: one conventional header per line at column 0, with a blank line between entries.
    - End each line with ` (#N)`, so the PR link survives.
    - Write no bodies, and no `BREAKING-CHANGE:` text anywhere; that string alone forces a major version.
  - Then re-run the last `Release` run with `gh run rerun <id>`, because `release.yml` has no dispatch trigger. release-please
    re-reads PR bodies live and regenerates the release PR.
  - The first occurrence of the begin marker in a body wins, so never mention it in prose above the block.
  - The override works only on squash commits. On a merge commit every constituent commit carries it, and the
    entries duplicate.
- Keep the subjects intact either way — release-please parses them.

### Terraform

- **Every module must declare `required_providers` with an upper bound.**
- **Any new Azure resource uses an [Azure Verified Module](https://azure.github.io/Azure-Verified-Modules/) when one is *Available*.** Check the [resource index](https://azure.github.io/Azure-Verified-Modules/indexes/terraform/tf-resource-modules/) and the [pattern index](https://azure.github.io/Azure-Verified-Modules/indexes/terraform/tf-pattern-modules/) before writing the resource. Operator rule, 2026-09-26.
- **Existing modules here are bespoke.** Migrate one to AVM only when a planned change already touches it, and never as a drive-by.
- In a PR that adds a resource, name the AVM module you considered and why you did or did not use it.
- Keep security-relevant defaults flat.
- **So: measure, don't assume.** Run checkov `-d .` from the repo root (never `-d modules/<x>` alone — the at-risk instance is the one rendered through the `module` call, and Checkov reports only that nested instance) before and after, and diff the failed-check sets. Do not pre-emptively add a skip.
- Terraform itself has the same indirection, with a sharper consequence: an `optional()` default is substituted **before** the value reaches any `coalesce()`, so `coalesce(var.database.backup_retention_days, ...)` can never see `null` while that attribute declares `optional(number, 7)`. Any environment-aware default written that way is dead code. Leave the object attribute's default off and select in the `*_config` local.
- Limits worth stating in any report: these are greenfield **create** plans, so they prove identical planned *arguments*, not provider-side diffing against real state — and mocks bypass `PlanResourceChange`, so **`# forces replacement` is invisible**. ForceNew claims must be sourced from the provider docs, not from these plans.
- **1. `terraform console` for expression semantics.** Run against the real module, not a copy, with `TF_DATA_DIR` pointed outside the repo. Delete any `.terraform.lock.hcl` it leaves behind.
