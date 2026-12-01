# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**Commit metadata policy: read [AGENTS.md](AGENTS.md) first.** No vendor or AI-tool names in
commit messages, trailers, branch names, tags or PR text; every commit authored and committed
by the configured git identity; never `--no-verify`. Run `sh .githooks/install.sh` once per clone.

## Project Overview

Reusable Terraform/OpenTofu modules for deploying WordPress on Azure. A consumer repository calls the composition module at `modules/wordpress-site`, which orchestrates 10 sub-modules in a two-layer dependency model.

## Commands

```bash
# Format. CI formats with Terraform 1.17.2 (`TERRAFORM_VERSION` in validate.yml); use the same binary
terraform fmt -recursive -check -diff
terraform fmt -recursive

# Validate a module (must init first, no backend needed). CI validates on 1.17.2 and on the
# consumer's 1.9.8 (`TERRAFORM_VERSION_CONSUMER`); a module should pass on both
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

# validate.yml "Validate" (Terraform 1.17.2) and "Validate on consumer Terraform" (the consumer's
# version, TERRAFORM_VERSION_CONSUMER in validate.yml): init and validate each module with both.
# TF_CONSUMER is the path of the second binary. A module must pass on both.
TF_CONSUMER_VERSION=1.9.8
"${TF_CONSUMER:?set TF_CONSUMER to the path of the consumer-version terraform binary}" version | grep -Fqx "Terraform v${TF_CONSUMER_VERSION}" || { echo "TF_CONSUMER must be Terraform ${TF_CONSUMER_VERSION}"; exit 1; }
for tf in terraform "$TF_CONSUMER"; do
  for m in modules/wordpress-site modules/shared-infrastructure modules/app-service modules/database modules/storage modules/key-vault modules/networking modules/dns-zones modules/cloudflare modules/front-door modules/monitoring; do
    "$tf" -chdir="$m" init -backend=false && "$tf" -chdir="$m" validate || exit 1
    if [ "$tf" = "$TF_CONSUMER" ] && compgen -G "$m/tests/*.tftest.hcl" > /dev/null; then
      "$tf" -chdir="$m" test || exit 1
    fi
  done
  # leave nothing behind: lock files make terraform-docs resolve providers differently from CI
  rm -rf modules/*/.terraform modules/*/.terraform.lock.hcl
done

# validate.yml "Checkov": Checkov 3.4.5 (bridgecrewio/checkov-action v12.3141.0), as the suffixed install this file prescribes (keep plain checkov off PATH)
RENDER_EDGES_DUPLICATE_ITER_COUNT=50 checkov@345 -d . --framework terraform --quiet --skip-check CKV_TF_1,CKV_TF_2,CKV_AZURE_225,CKV_AZURE_13,CKV_AZURE_88,CKV_AZURE_222,CKV_AZURE_17,CKV_AZURE_94,CKV_AZURE_189,CKV_AZURE_109,CKV_AZURE_41,CKV_AZURE_211,CKV_AZURE_212,CKV_AZURE_206,CKV_AZURE_33,CKV_AZURE_59,CKV_AZURE_34,CKV2_AZURE_32,CKV2_AZURE_56,CKV2_AZURE_21,CKV2_AZURE_40,CKV2_AZURE_33,CKV2_AZURE_1

# validate.yml "Documentation": terraform-docs 0.20.0 (terraform-docs/gh-actions v1.4.1), fail-on-diff
for m in modules/wordpress-site modules/shared-infrastructure modules/app-service modules/database modules/storage modules/key-vault modules/networking modules/dns-zones modules/cloudflare modules/front-door modules/monitoring; do
  terraform-docs markdown table --indent 2 --output-mode inject --output-file README.md --output-check "$m" || exit 1
done
```

On Windows the checkout is CRLF. Run the commands on an LF copy: `tmp=$(mktemp -d) && git -c core.autocrlf=false archive HEAD | tar -x -C "$tmp" && cd "$tmp"` (`git archive` applies the checkout-time line-ending conversion unless told not to, and it copies the last commit only, so commit what you want checked first). A command that needs the git index (`git ls-files`, `git diff`) runs in the checkout itself, not in the copy. Where a tool reads a single file, strip `\r` with `sed 's/\r$//'`.

terraform-docs --output-check fails on the default branch when measured on a Windows machine on 2026-10-11 because modules/wordpress-site/README.md is out of date.

- semgrep.yml: runs in CI only: `semgrep ci` needs SEMGREP_APP_TOKEN (semgrep 1.185.0).
- terraform-scan.yml: runs in CI only: the shared scan workflow at v3.1.5 (Trivy IaC, Checkov, tflint) uploads SARIF.
- commit-hygiene.yml "Commit Metadata": runs in CI only: it reads the push or pull_request_target event. The same scanner is `.githooks/branding-guard.sh`, installed with `sh .githooks/install.sh`.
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

**CDN provider pattern:** Single `cdn_provider` variable controls which CDN is active: `"cloudflare"`, `"azure_front_door"`, or `"direct"`. Only one is created. Front Door uses `azapi_update_resource` to inject the FD GUID into IP restrictions after creation (avoids circular dependency).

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

## CI Pipeline (.github/workflows/validate.yml)

Seven jobs: Format Check (`terraform fmt`), Validate (11 modules), Validate on consumer Terraform (the same 11 modules), Checkov, Review guard, Documentation (terraform-docs), Scan configuration. Format Check and Validate run **Terraform 1.17.2**; Validate on consumer Terraform runs **1.9.8**, the version the consumer's CI runs (both decided 2026-11-13). Each is installed by `hashicorp/setup-terraform` pinned to a commit SHA with `terraform_wrapper: false`. Each version lives once, in the workflow-level `TERRAFORM_VERSION` and `TERRAFORM_VERSION_CONSUMER`, and each job's `Terraform Version` step fails if the installed CLI does not print exactly the version that job asked for. So CI validates every module on both versions and formats on 1.17.2 only.

The consumer leg is a separate job, not a second matrix dimension, because the branch rules require the checks `Validate (modules/<name>)` by name: a second dimension would rename them and the required checks would wait forever. Its checks are named `Validate on consumer Terraform (modules/<name>)` and are not required until the maintainer adds them to the branch rules. After validation it runs `terraform test` for each module with `tests/*.tftest.hcl` files. These committed suites use plan-only runs with mocked providers, so test execution needs no cloud credentials. Initialization still needs provider binaries. Keep the two module lists in the workflow identical. Move `TERRAFORM_VERSION_CONSUMER` when the consumer moves, not when a new release appears.

Why two versions: a construct that needs a newer CLI passes on 1.17.2 and fails for the consumer (`false && tobool("x")` is an error on 1.9.8 and `false` on 1.17.2, because the logical operators short-circuit from 1.12). `validate` on 1.9.8 catches syntax the older CLI rejects and errors in constant expressions such as that one. It treats input variables as unknown, so a guard written as `var.x != null && var.x.y` validates on both versions and fails only in a 1.9.8 plan with `x = null` (measured 2026-11-13): check a change that leans on short-circuiting with a plan or `terraform console` on a 1.9.8 binary. Neither job runs the modules' `>= 1.6.0` floor. Until 2026-11 Format Check and Validate ran 1.9.8; at the switch `fmt -recursive -check` and `validate` on all 11 modules gave the same results on both CLIs, and mock-provider plans of the composition module planned the same resources and argument values (1.17.1 also printed the providers' write-only attributes, which 1.9.8 does not render). Until 2026-09 the jobs ran OpenTofu 1.6.0; `fmt -recursive -check` was clean on both CLIs at that switch. The branch rules for `main` require Format Check, Checkov, Documentation and the 11 `Validate (modules/<name>)` checks from this workflow (read 2026-11-13). Validate on consumer Terraform, Review guard and Scan configuration run on every pull request and are not among the required checks, so a red one does not block the merge button: fix it before merging all the same. IaC misconfiguration scanning is covered by the Terraform Security Scan workflow (Trivy IaC + Checkov + tflint); the standalone tfsec job was removed (EOL, folded into Trivy; aquasecurity org IP allow-list 403s the action download on runners).

**That workflow's Checkov is not the Checkov job's, but it shares its settings.** `terraform-scan.yml` calls auto-code-scanning's reusable scan, pinned by SHA (v3.1.5). It runs the Checkov that release pins (3.4.5, through the checkov-action release that v3.1.5 pins), the same version as the Checkov job's, with `soft_fail`, and it reads auto-code-scanning's own `configs/azure/.checkov.yaml`, whose skip list is empty. A job in `terraform-scan.yml` parses the trusted base's `validate.yml` Checkov step on pull requests (the current commit otherwise), separately checks proposed policy drift, and passes its `skip_check` and `RENDER_EDGES_DUPLICATE_ITER_COUNT` as the scan's `checkov-skip-checks` and `checkov-render-iter-count` inputs, so each is written once. The scan merges the explicit skip list with its own. In v3.1.5 unchanged inline skips on the same resource and file as the trusted base are honoured, including resources inside nested local modules and plain, `for_each` or `count` module calls with unchanged names and literal sources; new or modified skips require exact occurrence approvals using schema 2.0. This repository has no suppression registry or baseline. Move the `uses:` pin and `scanning-repo-ref` together at v3.1.5: the setup job copies a helper from `scanning-repo-ref`, so a `uses:`-only bump fails it. The scan caller's `terraform-scan` job grants `actions: read` alongside `contents: read`, `security-events: write` and `pull-requests: write`, matching the reusable SARIF jobs' permission ceiling; the workflow level grants only `contents: read`. Do not add a third skip-list source, and keep `skip_check` in the format "Checkov skip_check Format" requires: the job strips spaces and drops duplicates before it passes the list on, but the Checkov action's own handling of a folded block is what has misled before.

**`claude-review` was failing on every PR — an expired `CLAUDE_CODE_OAUTH_TOKEN`, not the workflow.
Resolved 2026-08-02 by rotating the secret; it has been green since.** If you are reading a red
`claude-review` on an older PR, that is the pre-rotation window, not a regression from your change.
At the time of those failures (through 2026-08-02), `main` had no branch protection, so nothing gated those PRs and they merged red. As read on 2026-11-13, an active repository ruleset now requires 16 status checks on `main`.

> **Corrected 2026-08-02.** This file previously blamed an empty `ANTHROPIC_API_KEY`. That is the
> wrong secret: `claude-code-review.yml` passes `claude_code_oauth_token`, and `ANTHROPIC_API_KEY`
> is *expected* to be empty. The workflow is fine and needs no edit.

Evidence, kept in case it regresses again — the failure is deliberately hard to read, because the action
logs only `Claude execution failed: result is_error:true` and hides the message ("full output hidden
for security"). Debug mode does **not** lift that redaction; only `show_full_output: true` does.
Diagnose from the result record instead:

- **Expired credential:** `num_turns: 1`, `duration_ms` ≈ 2000, `total_cost_usd: 0` — rejected before
  any billable token. A genuine review reports 3–16 turns and a non-zero cost.
- Runs here succeeded through **2026-06-15** on this same token, then every run from 2026-08-02
  failed — 18 in a row across 9.6 h — until the rotation below ended the window. The first run on
  the fresh token went green in 41 s, well clear of the ~2 s expired signature.
- Same day, same `anthropics/claude-code-action@v1`, same Claude Code v2.1.220, same
  `claude-sonnet-5`, byte-identical workflow: another repository in the organization **passed** at
  15:51 mid-window. The only difference is token age. That mid-window success also rules out an
  account-wide usage limit, which would be time-boxed and hit every repo at once.
- The same expiry hit `auto-code-scanning` and `multi-ai-deep-research-pipeline` on 2026-07-26; both
  were fixed by rotating the secret and passed seconds later. This repo was missed.

Rotate it (the value cannot be recovered — it must be re-minted):

```bash
claude setup-token   # interactive; prints a fresh token
gh secret set CLAUDE_CODE_OAUTH_TOKEN --repo agenticcodingops/azure-wordpress   # paste at the prompt
```

**Do not edit `claude-code-review.yml` to test this.** The action verifies the workflow file is
byte-identical to the copy on the default branch; any PR that touches it makes the action *skip*
with "Workflow validation failed" and report **green** without reviewing anything. Several of this
workflow's historical "successes" are exactly that — a skip, not a review.

**Until 2026-09-24 a green review also meant nothing was posted.** The token rotated that day
worked (4 turns, non-zero cost), yet no comment ever appeared. Not a permission problem — the
action swaps in its own app token. The `code-review` plugin posts **only** when its prompt carries
`--comment` ("If `--comment` argument was NOT provided, stop here"), and its `gh` and
inline-comment tools must be allowed through `claude_args --allowedTools`, mirroring the plugin's
own `allowed-tools` frontmatter. The workflow now passes both, and pins both actions to commit
SHAs because the job holds a write token and the OAuth secret. Two consequences worth knowing:

- **Each head commit gets its own review (#188).** Left to itself, the plugin stops once Claude has
  commented on the PR at all, so it reviewed a PR only once, on open. The step "Find the head to
  review" now decides, outside the model, and runs first. It reads the live head, not the event's
  SHA: a run queued behind a review, re-run, or preceded by a bot push that starts no run of its
  own, reviews the newest commit. It skips the review step when the app (type `Bot`, login
  `claude[bot]`) has a comment whose first line is `Reviewed head: <that SHA>`, so a user's comment,
  or a user named `claude`, cannot match. It pins the review to that commit: the checkout is that
  SHA, and its diff (the compare API's `base...head`) is saved to `review.diff`, which the prompt
  reads in place of `gh pr diff`, which shows whatever is the head at the moment. A push during a
  review therefore changes nothing under it. The prompt's REVIEWED HEAD rules review that SHA, pass
  it as `commit_id` on inline comments, and end every review with that summary, issues or not, so a
  re-run on the same commit posts nothing. Two gaps remain. The mention workflow posts as the same
  app, so if asked to write the marker it could suppress the review of one commit. A bot push
  after the head step leaves that bot head unreviewed, as bot pushes always were. The plugin also
  skips PRs it judges automated or trivial, and then posts no marker, so the next push is reviewed
  again.
- A green check with no comment can still mean "skipped" (see above) — check the PR for the
  review comment before treating it as a clean review.
- `gh pr comment` is allowed only for the triggering PR, by number or by URL, and only with one
  body file, `$GITHUB_WORKSPACE/.review-summary.md`, as exact rules with no wildcard. Injected PR
  text cannot post on another PR, or post a file such as `.git/config`. If a clean PR gets no
  "no issues found" summary, look for a permission denial in the job log: the review used some
  other `gh pr comment` form. Loosen it only by adding another exact rule.
- PRs a bot opened are skipped (job-level `if`), so dependency-update PRs show the job as skipped,
  not failed.

**`--comment` and the allow-list were still not enough (#49 posted nothing, 5 and 25 denials).**
Reproduced locally with the same CLI version, `--plugin-dir` pointing at the plugin, and
`--setting-sources project`. The job log hides the full output, and turning `show_full_output` on
would publish it in this public repo's logs. Left to itself, the model fetches the head SHA with
`gh api`, reads large saved output through the shell, and writes comment bodies as heredocs. The
allow-list denies all three, so nothing is posted. The prompt now appends **POSTING RULES**
(`gh pr view --json headRefOid`, the Read tool, the inline-comment tool, `--body-file` written with
`Write`). With them the summary went out as `gh pr comment <N> --repo … --body-file …`, which the
bound rule allows. Each full review costs roughly $1–5 of subscription usage, because the plugin
runs Opus sub-agents.

The plugin's own frontmatter lists an **unbound** `Bash(gh pr comment:*)`, and the CLI **honours
that grant** in a non-interactive run. Re-measured 2026-10-31 on CLI 2.1.281, 2.1.302, 2.1.310,
2.1.314 and 2.1.316, and on 2026-11-19 on 2.1.325 (the CLI action v1.0.276 installs), with this workflow's exact `--allowedTools` and `--disallowedTools`: a probe
command carrying the plugin's frontmatter ran `gh pr comment 999 …` on a different PR every time
(two runs per version), and a control command without the grant was denied every time. An earlier
note here said the grant authorized nothing on 2.1.281; that does not reproduce. So the exact-PR,
exact-file rules in `--allowedTools` only approve three forms; they do not forbid the rest, and
injected PR text could have posted on another PR or posted `--body-file .git/config`.

**Permission mode.** From action v1.0.276 sessions start in auto mode, where a classifier approves
tool calls that no allow rule covers. Every measurement here ran in the earlier mode, so the review
passes `--permission-mode default` (an unlisted call is denied) and `claude.yml` passes
`--permission-mode acceptEdits` (edits run, other unlisted calls are denied). Remove either only
after measuring the guard and the allow rules in auto mode.

The boundary is a `PreToolUse` hook, written by the "Write the review comment guard" step and
installed through the action's `settings` input. It is an **allow-list, not a keyword match**
(a first version matched the word `comment`; review found that quoting tricks such as
`comm''ent` get past a keyword, so it was replaced). A shell call (`Bash`, `Monitor` or
`PowerShell`) passes only if it is byte-for-byte one of the three `gh pr comment` forms
`--allowedTools` names, or a single
`gh pr view|diff|list`, `gh issue view|list` or `gh search <kind>` call whose words contain nothing
the shell would expand or split and no `--jq`, `--template`, `-q` or `-t`; everything else exits 2.
"Nothing the shell would expand or split" is the part that went wrong twice in review, and both
times the cause was the guard's regex reading a command differently from bash: a backslash inside
double quotes (it escapes the closing quote, so a `;` that looks quoted runs), and an unquoted `#`
(it starts a comment, so a quote after it is not a quote and the next line runs). The guard now
rejects every backslash, every unquoted `#`, and any line break or control character, and counts a
quoted string only as a whole word. Do not loosen the word grammar without running the differential
fuzz again: it feeds generated commands to the guard, then runs each accepted one in real bash with
a stub `gh` and requires exactly one call with the predicted arguments (5,100 runs across
six seeds, none differed; a copy with the backslash exclusion removed does differ).
A write by `Write`, `Edit`, `MultiEdit` or `NotebookEdit` passes only for the summary file. The
hook command ends in `|| exit 2`, so a crash or a missing `node` blocks every call, and a watchdog
blocks a hang at 10 seconds because a timed-out hook does not block.

The file side matters as much: the guard script and the settings that install it are files, and the
review's `Write` was unrestricted, so it could have replaced either. `--allowedTools` now names an
`Edit(...)` rule for the summary file only, and `--disallowedTools` denies `Edit(...)` on the
runner temp directory, `~/.claude` and `.git`. Use `Edit(path)`, never `Write(path)`: a `Write(path)`
rule is never matched by the file permission checks, and an `Edit` rule covers the Write tool.
Paths are `//` plus the absolute path.

Two more ways round the hook were found after it merged, and the second is why the matcher is `*`:

- **Settings from the checkout.** The review runs in the pull request's head. A `.claude/settings.json`
  there with `{"disableAllHooks": true}` stopped a loaded hook (measured on 2.1.316 and 2.1.325: the
  other-PR comment ran), because the action loads user, project and local settings by default and the project
  ones win. `claude_args` now passes `--setting-sources user`; the action supports it for exactly
  this reason (`parse-sdk-options.ts`, "to avoid in-repo configs"), and with it the same file changed
  nothing. The hook lives in the user settings, which the `settings` input writes.
- **Other tools that run commands.** `Monitor` runs a shell command under the same permission rules
  as `Bash`, so the plugin's `Bash(gh pr comment:*)` grant approves it. What a hook is told differs
  by CLI version: `Monitor` reaches it as `Bash` on 2.1.316 and as `Monitor` on 2.1.302, where a
  Bash-only matcher let a `Monitor` comment on another PR run. The matcher is therefore `*`, and the
  guard is default-deny: it passes reading and listing the checkout (`Read`, `LS`), sub-agents, task tracking and `ToolSearch`, and the inline-comment tool, applies the shell grammar
  to `Bash`, `Monitor` and `PowerShell`, restricts file writes to the summary, and blocks every other
  tool, so a tool added to the CLI later fails closed. That includes `Grep` and `Glob` (#188): the
  guard does not check the paths they search, so they are blocked rather than exempted, and
  `--disallowedTools` denies them as well. If a review loses a tool it needs, add it to
  `NO_IO` in the guard and to the test table; do not widen the matcher back to a list.
- **The plugin's own command.** The review starts from `/code-review:code-review`. On CLI 2.1.316
  the command is expanded up front, but on 2.1.281 the model runs it through the `Skill` tool, and
  blocking that made a read-only run improvise a review with none of the plugin's steps. The guard
  therefore allows the `Skill` tool for that one command, by exact name, and blocks every other
  skill, because a skill's body can carry its own `allowed-tools`.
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

The test (`scripts/tests/test_review_comment_guard.py`, run by the `Review guard` job) extracts the
guard from the workflow, so the guard that ships is the one that is tested. It checks the hook wiring,
runs the decision table through the script, and runs the differential against real bash. It fails the
build if any of these is put back: a backslash allowed in double quotes, an unquoted `#`, line breaks,
a fail-open hook command, a narrow matcher, a missing `--setting-sources user`, a default-allow guard,
`Monitor` or `PowerShell` dropped from the shell tools, a bare `Write` allow, a review plugin installed
from a branch or from an unchecked fetch, `Grep` or `Glob` passed without a check, or a review that is
not tied to the head commit that started it.
`scripts/tests/mutate_review_guard.py`, in the same job, proves that: each row puts one known bug into a
copy of the workflow and fails unless a named test goes red. When a review finds a gap in the test, add its
row there. The test's copies in other repositories are identical, so change them together.

Tested on 2.1.281, 2.1.302 and 2.1.316: another PR blocked, the exact form ran, a quoted search ran,
a missing guard script blocked everything, a control `Write` replaced the guard path and the hook
blocked it. On 2.1.316 the grant did not approve a `comm''ent` or `comm\ent` spelling, so that
route was never open, but the allow-list does not depend on it. A deny rule cannot do this job,
because deny rules cannot narrow a grant. Re-measure with that probe before loosening the guard or
bumping the action pin: a PR that edits the workflow cannot be reviewed by it, so the next review
after a bump is the first proof it still posts.

**The review's sub-agents must run in the foreground (2026-10-05).** On this pinned action (CLI
2.1.281) the plugin's sub-agents can start in the background, either with no `run_in_background`
argument or by asking for it. The main agent then ends its turn to wait for them, which ends the
run: nothing is posted, and the check stays green. It comes and goes. Measured on the same pinned
action, four of six runs failed this way, and the two that posted ran every sub-agent in the
foreground. The review step now sets `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`, which turns off
background tasks, the sub-agent tool's `run_in_background` included, through the action's
`settings` input (`env`), the action's documented route for custom variables. A step-level `env:`
would not reach the CLI, because the action's run step passes only the variables it lists. The
POSTING RULES ask for the foreground too. On the same pinned action, the first full review after
the change started seven sub-agents with the argument unset, the case that had run in the
background, and none did: all seven completed, and the review posted. **Here the evidence is
hidden:** with `show_full_output` off, the job log does not print the result record's
`subagent_stats` (`started_in_background`, `completed`, `spawned`), and a PR that edits the
workflow cannot review itself. A posted review alone proves nothing, because the failure comes and
goes.

**Hardening ported from auto-code-scanning (2026-10-05).** The review job holds a token that can
write to PRs, and the action puts its own token in `GH_TOKEN` and the checkout's `.git/config`, so
text in a PR could try to make the review disclose one. The workflow now:

- runs one review per PR at a time (a per-PR `concurrency` group, not cancel-in-progress, so a
  push during a review cannot start a second one that posts first);
- checks out with `persist-credentials: false` (the pinned checkout v7.0.1 would otherwise keep the
  job token in a file under `$RUNNER_TEMP` that the checkout's git config includes), and deletes
  whatever the PR put at the summary's path before the review runs;
- asks for the action's token with `contents: read`, `pull_requests: write` and `issues: read`
  (`additional_permissions`), so a leaked token can neither push code nor write issues. The action
  merges these lines over its defaults (all three write), so a scope left out stays write, and the
  job's own `permissions:` block does not bind this token (#188);
- denies the file tools `.git/**`, and `--jq`, `-q`, `--template` and `-t` on `gh`, which can read
  environment variables;
- tells the review, and every agent it launches, to read the diff from `review.diff` in the runner
  temp directory with the Read tool (one exact `Read(...)` allow rule), not with `gh pr diff`: a
  redirect of that command into a file is checked as a file write, which the allow-list denies, and
  the command shows the live head, not the commit under review (#188).

This narrows token disclosure but does not stop it: deny rules match command text, and read-only
shell commands can still print the token, which stays live until the job ends.

`validate.yml` triggers **only on pushes and PRs targeting `main`**. A stacked PR (base = another feature branch) runs none of Format/Validate/Checkov/Documentation — only Semgrep and the reusable scan. Verify stacked work locally (below) and retarget to `main` before relying on CI.

## Commit Metadata Guard (.github/workflows/commit-hygiene.yml)

Policy, prohibited items and setup live in [AGENTS.md](AGENTS.md). What follows is the
repo-specific behaviour it does not cover.

**The allow-list carries three addresses, and two of them exist only for merges made on
github.com.** `.githooks/allowed-authors.txt` is read by the `commit-msg` and `pre-push` hooks
*and* by the workflow, so one edit changes every layer at once.

| Address | Why it is listed |
| --- | --- |
| `hassan.abbas@agenticcodingops.com` | The local `git config user.email`. |
| `vibecoddingops@outlook.com` | The GitHub account's commit email. It authors every web-UI merge on `main`, and every release-please commit (`RELEASE_PLEASE_TOKEN` belongs to that account). |
| `noreply@github.com` | GitHub's web-flow committer on every web-UI merge. |

**A merge made through the API picks its author email for you,** and that address is not guaranteed to be on
the list. Pass an allow-listed address explicitly: `mergePullRequest(input: {..., authorEmail: ...})` in
GraphQL, with `expectedHeadOid` pinned. #63 was merged that way.

Without the last two, every push to `main` fails the check: at setup, 60 of the 76 commits on
`main` used only those two identities. Listing them would also let a local commit claim one, so
`commit-msg` additionally requires author and committer to equal `git config user.name` /
`user.email` exactly. `pre-push` and CI check only the allow-list — they must accept commits
GitHub made — so a `--no-verify` commit that claims a GitHub-side identity still gets through.

**The PR check cannot be weakened from inside the PR.** It runs on `pull_request_target`, which
takes the workflow, the guard and the allow-list from `main` and reads the PR's commits, title
and body only as data. Two consequences: a PR that edits any of those files is judged by
`main`'s version until it merges, and the PR that introduced the workflow had no PR check at all
(only the advisory push run). Never add a step to that workflow that checks out or executes the
PR head — under `pull_request_target` that is the classic privileged-checkout hole.

**Branch protection is what closes direct pushes to `main` — keep it on.** Push runs take
everything from the pushed revision, the workflow file included, so a direct push could weaken
the guard, the allow-list or the workflow and be judged by its own weakened copy. No workflow
change can close that. As read on 2026-11-13, two layers on the default branch require a PR, and the active repository ruleset also requires Format Check, Checkov, Documentation, terraform-scan / Aggregate Results, semgrep/ci and the 11 `Validate (modules/<name>)` checks:

- the repository ruleset `required-PR` (id `23947709`): active, **no bypass actors**, and it also
  blocks deletion and force-push. This is the layer that actually stops a direct push.
- a classic branch-protection rule on `main`. Its `enforce_admins` is off, so on its own it
  would let an admin push directly; the ruleset covers that.

Both require **0** approvals, on purpose. GitHub does not let an author approve their own PR, so
with a sole maintainer any non-zero count blocks every merge (it blocked #46 until changed). If
bypass actors are ever added, use **pull request** mode only — `always` reopens direct pushes.

```bash
gh api repos/agenticcodingops/azure-wordpress/rulesets/23947709 --jq .enforcement   # must be: active
```

**Automated sources, and why the allow-list cannot fix them:**

- **Dependabot.** `identity_check` rejects any `[bot]` or `bot@` address *before* it reads the
  allow-list, so listing `49699333+dependabot[bot]@users.noreply.github.com` changes nothing.
  GitHub's squash merge also adds a `Co-authored-by: dependabot[bot]` trailer, which
  `branding_scan` rejects on its own. Dependabot PRs fail, and so does the push to `main` when
  one merges.
- **release-please PRs.** release-please's default PR footer ("This PR was generated with
  Release Please") matches `BRANDING_ERE`, so the PR check failed on every release PR up to
  4.3.1 (#132). `release-please-config.json` now sets a neutral `pull-request-footer`; the footer
  is what failed the check. It also sets a neutral `pull-request-header`: the default header's
  `:robot:` shortcode does not match `BRANDING_ERE`, but GitHub renders it as the robot emoji,
  which `AGENTS.md` prohibits in PR text. Keep both free of anything `BRANDING_ERE` matches. The release commit and its squash merge
  (`chore(main): release X.Y.Z (#N)`) were always clean, so the push to `main` passes.

Do not "fix" either by adding bot addresses to the allow-list; it cannot work.

**Branches cut before the guard fail it.** Their commits carry the old attribution trailers
(`feat/scm-network-posture` has four). They fail Commit Hygiene until reworded.

**Hooks vanish on those same branches.** `core.hooksPath` is per clone, not per branch. Check
out a branch without `.githooks/` and git runs **no** hooks — not the guard, not lefthook —
silently. Merge `main` into it before committing there. Do not unset `core.hooksPath` to get
lefthook back: that trades the metadata guard for the scanners, and AGENTS.md forbids it.

**Branded paths trip the guard.** This file, the agent settings directory, two workflows and the
dependency-update config (`.github/` + the bot's name + `.yml`) have a vendor name in their path.
Naming one in a commit subject or PR body is blocked, so describe it instead ("the project
guidance file", "the dependency-update config").

**The dependency-update bot's own name is on the vendor list.** `BRANDING_ERE` includes it, so
the word cannot appear in a commit message, branch or tag name, tag message, or PR title or body
— including a human's "revert the bot's azurerm bump" commit. Refer to the PR number instead
("revert #29"). It is also rejected as an author or committer name.

**`commit-msg` treats `#` lines as comments; `pre-push` and CI do not.** In the editor buffer
those lines really are comments — they include the branch name and the staged-file list — but
`git commit -m` stores them verbatim. A byline written as `# ...` therefore passes `commit-msg`
and is caught at push.

## Landing Stacked Work

**Do not stack PRs in this repo.** On 2026-08-02 a three-PR stack silently lost an entire release:

| PR | Base | Merged |
|---|---|---|
| #19 | `main` | 10:20:22 |
| #20 | `fix/pin-azurerm-4x` | 10:21:28 |
| #21 | `feat/key-vault-extra-secrets` | 10:21:47 |

PR #19 was squash-merged into `main`, which deleted its head branch. PRs #20 and #21 then
merged into branches that no longer fed anywhere. Both show **MERGED** in the GitHub UI;
neither reached `main`. The gap went unnoticed until a later session found `extra_secrets` absent
from `main` and re-landed all five commits via #23. Meanwhile release-please had already
opened a release PR proposing a **major** version carrying the breaking network changes and
none of the features that justified them.

Three compounding traps, each of which hid the failure:

1. **A squash-merge makes the base diverge.** The squash is a new commit object holding the
   same tree, so `git diff --stat <original> <squash>` prints nothing while the two are
   ancestrally unrelated. A stacked branch still carrying the pre-squash original merges
   cleanly wherever its later commits touch *different hunks*, and conflicts only where a
   later delta overlaps a region the squash also rewrote — so a conflict is possible, not
   guaranteed. In #23 exactly one file conflicted (`modules/wordpress-site/main.tf`); every
   other file both sides had touched auto-merged.

2. **Detect conflicts with `merge-tree --write-tree`, not the legacy three-argument form.**
   The legacy form *does* emit markers, but as unified-diff additions (`+<<<<<<< .our`), so
   an anchored `grep '^<<<<<<<'` reports zero and reads as "clean". The modern form exits
   non-zero on conflict, names the paths, and touches neither the worktree nor any branch —
   no scratch branch to clobber:

   Exit status is the signal: **0** clean, **1** conflict, other values an error whose output
   is unspecified. Measured here (git 2.54): unrelated histories give **128**, so branch on
   the status rather than using `if`/`else`. But **1 is not exclusively "conflict"** — an
   unresolvable ref also exits 1, printing `not something we can merge` on *stderr*. Redirect
   only stdout, so that message stays visible.

   Capture the status immediately and re-exit with it. If you branch on `$?` and let the
   conflict arm end in a `… | sed` pipeline, the script's own status becomes `sed`'s — **0** —
   so wired into a gate it reports conflicts and then passes. Fail closed on the fetch too, or
   you silently check a stale `origin/main` and get a false clean:

   ```bash
   #!/usr/bin/env bash
   # conflict-check.sh <branch> — exit 0 clean, 1 conflict (or bad ref: see stderr), 2 no fetch
   branch=$1
   git fetch -q origin || { echo "fetch failed — refusing to check a stale ref" >&2; exit 2; }
   git merge-tree --write-tree origin/main "$branch" >/dev/null   # stderr deliberately not redirected
   status=$?
   case $status in
     0) echo "clean" ;;
     1) git merge-tree --write-tree --name-only origin/main "$branch" | sed -n '2,/^$/p' ;;
     *) echo "merge-tree errored — check the refs" >&2 ;;
   esac
   exit $status          # NOT the pipeline's status
   ```

3. **A conflicted PR gets no `pull_request` workflow runs.** GitHub cannot build the merge
   ref, so every `pull_request`-triggered workflow is skipped. Measured on #23: while it was
   `CONFLICTING` there were **zero** runs against its head SHA — not `validate.yml`, not
   `terraform-scan.yml`, and not `semgrep.yml` or `claude-code-review.yml` either, even though
   those two carry no `branches:` filter.

   The scope matters: workflows on *other* triggers are unaffected. `claude.yml` fires on
   `issue_comment` / `pull_request_review_comment`, so `@claude` still answers on a conflicted
   PR — which makes it look alive while the gates that matter never ran.

   Mergeability alone does not prove any of this — a PR can pass CI and *later* go
   `CONFLICTING`/`DIRTY` when `main` moves, which does not erase the earlier runs. Query by
   the exact head SHA rather than by branch, or stale runs on older SHAs come back and are
   easy to misread as current:

   ```bash
   head_sha="$(git rev-parse HEAD)"
   gh api "repos/agenticcodingops/azure-wordpress/actions/runs?head_sha=${head_sha}" \
     -q '.workflow_runs[] | "\(.conclusion // .status)\t\(.name)"'
   ```

**Instead:** target `main` directly, one PR at a time; merge each fully and let release-please
settle before opening the next.

**Merge vs squash.** Prefer a **merge commit** only when *every* commit in the PR is a real
release unit, so each `feat:`/`fix:` subject reaches `main` and earns its own changelog entry.
If the branch carries `wip`/`fixup`/`address review comments` noise, **squash** instead —
release-please parses every subject that lands, and a merge would drag the noise into the
changelog. That is why release-please's own default recommendation is squash-merge.

**A release-unit PR that was squash-merged anyway** reaches the changelog as a single PR-title entry.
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

v4.1.0 was released this way, after #62 and #65 were squash-merged (release-please 17.6.0, the version
action v5 bundles).

**Recovering an already-stacked branch** — two options, with a real trade-off:

- *Merge `origin/main` into the branch and resolve there.* Keeps every commit message
  verbatim, but leaves both the pre-squash commit and its squash as ancestors, so
  release-please counts the change twice. On #23 that produced a duplicate `fix:` line **and**
  a duplicate `BREAKING CHANGE:` bullet in #22, both removed by hand before releasing. Budget
  for that edit.
- *Rebuild on `main` with only the unlanded commits* —
  `git rebase --onto origin/main <squashed-base> <branch>`. No duplicate entries, but it
  rewrites SHAs, so force-push and re-request review.

  `<squashed-base>` is **the pre-squash commit on your branch whose content already reached
  `main` via the squash** — not `origin/main`, and not the squash commit. `rebase --onto`
  replays "commits in `<branch>` not in `<upstream>`", so naming that commit is what excludes
  the already-landed work. Confirm before running it:

  Confirm it against the **squash commit** — `<squash-commit>`, the commit the base PR
  produced on `main` — not against `origin/main` itself. `origin/main` is a moving tip: any
  unrelated commit landing after the squash makes the diff non-empty even when your base is
  correct. (Measured: `git diff --stat 27443d7 origin/main` reports 20 files today, versus
  empty against `8d81c74`.) Three separate checks:

  ```bash
  git diff --stat <squashed-base> <squash-commit>              # empty  = same content, right base
  git merge-base --is-ancestor <squash-commit> origin/main \
    && echo "squash is on main"                                # confirms it actually landed
  git log --oneline <squashed-base>..<branch>                  # must list ONLY unlanded commits
  ```

  Worked example from #23: `<squashed-base>` was `27443d7` and `<squash-commit>` was `8d81c74`
  — identical trees. Using the merge-base (`fd952bc`) instead would have replayed `27443d7`
  as well and reintroduced the very duplicate this option exists to avoid.

Keep the subjects intact either way — release-please parses them.

## Provider Version Pinning

**Every module must declare `required_providers` with an upper bound.** Lock files are gitignored and CI runs `terraform init -backend=false` fresh, so an unconstrained module resolves the newest major and breaks:

- `azurerm` is pinned `~> 5.6` in every module, and the bound is identical on purpose. The composition module calls the sub-modules, so Terraform intersects the constraints; one module on a different major cannot init. v4.0.0 moved the tree off 4.x. The 4.x code used arguments that 5.x renamed or removed (`enable_rbac_authorization`, subnet `service_endpoints`, `private_dns_zone_name`, Front Door `minimum_tls_version` and `behavior_on_match`, diagnostic `metric` blocks). Those names are history. A later major breaks the same way if a single module moves alone.
- `cloudflare` is pinned `~> 5.0`. `data.cloudflare_ip_ranges` renamed its attributes across majors: 4.x exposes `ipv4_cidr_blocks`/`ipv6_cidr_blocks`, 5.x exposes `ipv4_cidrs`/`ipv6_cidrs`. This repo uses the 5.x names.

Nine modules carry a `versions.tf`; `wordpress-site` and `shared-infrastructure` declare theirs inline in `main.tf`. Adding a module without constraints reintroduces the breakage silently — it only surfaces when a new provider major ships.

~~**Four constraints still break that rule at v4.0.1:** `azapi >= 1.12.0`, `random >= 3.5.0` and `time >= 0.9.0` in `wordpress-site/main.tf`, and `null >= 3.2.0` in `database/versions.tf`. The examples also declare `cloudflare >= 4.0.0`. They are bounded in the R2 batch of the platform-hardening programme; do not copy them.~~ **Resolved in v4.1.0:** every provider constraint in `modules/` and `examples/` now has an upper bound — azapi `>= 1.13.0, < 3.0` (1.13.0 is the first release whose `body` accepts an HCL object, which the Front Door restriction uses; `>= 1.12.0` was too low), random `>= 3.5.0, < 4.0`, time `>= 0.9.0, < 1.0`, null `>= 3.2.0, < 4.0`, and the examples' cloudflare `~> 5.0`.

## Azure Verified Modules First

**Any new Azure resource uses an [Azure Verified Module](https://azure.github.io/Azure-Verified-Modules/) when one is *Available*.** Check the [resource index](https://azure.github.io/Azure-Verified-Modules/indexes/terraform/tf-resource-modules/) and the [pattern index](https://azure.github.io/Azure-Verified-Modules/indexes/terraform/tf-pattern-modules/) before writing the resource. Operator rule, 2026-09-26.

- **If the module is Available,** call it with an exact version, and pass the AVM interfaces through rather than re-implementing them. As measured 2026-11-13, these are Available, all at 0.x except `avm-res-web-serverfarm` (2.x):
  - `avm-res-web-site`, `avm-res-web-serverfarm`
  - `avm-res-dbformysql-flexibleserver`
  - `avm-res-keyvault-vault` (listed as **Orphaned** in the index on 2026-11-13, not Available)
  - `avm-res-storage-storageaccount`
  - `avm-res-operationalinsights-workspace`, `avm-res-insights-component`
  - `avm-res-cdn-profile`
  - `avm-res-network-virtualnetwork`, `avm-res-network-privatednszone`
  - `avm-res-insights-actiongroup`, `avm-res-insights-activitylogalert`
- **Read the module's own constraints before calling it.** Registry data for the latest version of each, measured the same day:
  - Seven of the sixteen measured candidates declare the `modtm` provider. All but MySQL need Terraform ≥ 1.9 (Storage ≥ 1.10, Key Vault and network security group ≥ 1.11). CI validates with Terraform 1.17.2, which meets all of them, and with 1.9.8, the version the consumer's CI runs, which meets the ≥ 1.9 floor but not Storage's ≥ 1.10 or the ≥ 1.11 of Key Vault and the network security group. Adopting one of those three therefore fails the Validate on consumer Terraform job until `TERRAFORM_VERSION_CONSUMER` in `validate.yml` is raised, and it raises the Terraform version every consumer needs (the modules declare `>= 1.6.0` today).
  - As measured 2026-11-13, six cap azurerm below this tree's `~> 5.6`: MySQL (`>= 4.55.0, < 5.0.0`), CDN profile (`~> 4.0`), Key Vault (`< 5.0`), Log Analytics workspace (`< 5.0.0`), Front Door WAF policy (`< 5.0`) and autoscale setting (`< 5.0`). Terraform intersects the constraints, so they cannot init here; write the azurerm resource until they support 5.6. The Application Insights component module requires no azurerm.
- **If it is only Proposed, or absent** (as of that date: metric alert, scheduled-query rule, consumption budget, availability test), write the azurerm resource directly. Shape the variables to the AVM interface conventions so a later switch is cheap:
  - `lock = { kind, name }` (the current AVM spec adds an optional `notes`; `wordpress-site` and
    `shared-infrastructure` take it, and accept only `kind = "CanNotDelete"`, because ReadOnly blocks the POST
    list operations every refresh makes)
  - `diagnostic_settings` as a map
  - `role_assignments` as a map
  - `managed_identities = { system_assigned, user_assigned_resource_ids }`
  - `tags`
- **Existing modules here are bespoke.** Migrate one to AVM only when a planned change already touches it, and never as a drive-by:
  - Since version 1.3.0 of Terraform, a [`moved` block can cross a module package boundary](docs/avm-adoption-assessment.md#migration-mechanics), so the module can carry the move and the consumer pastes nothing. Use `import` plus `removed` as the fallback.
  - The AVM Key Vault module defaults to RBAC (`legacy_access_policies_enabled = false`); this repo uses access policies today. On a new vault the deployer needs `Microsoft.Authorization/roleAssignments/write` only for the assignments the module creates through its `role_assignments` inputs (all empty by default), but it still needs data-plane roles for any keys or secrets the module manages: Key Vault Crypto Officer for keys and Key Vault Secrets Officer for secrets, or Key Vault Administrator for both. Moving one of this repo's vaults to RBAC invalidates its access policies, so the App Service identities that read secrets would need role assignments in their place, unless `legacy_access_policies_enabled = true` keeps the policies.
- In a PR that adds a resource, name the AVM module you considered and why you did or did not use it.

## Static Analysis Constraints

**Checkov and Trivy resolve a plain variable's `default`, but cannot see through an `optional()` attribute inside an object-typed variable.** A secure default written as `storage = { network_rules_default_action = optional(string, "Deny") }` is reported as a misconfiguration (CKV_AZURE_35); the same default on a top-level variable passes. Verified: literal → pass, plain variable → pass, object attribute → fail.

This is why the Key Vault and Storage network settings are **top-level variables** (`key_vault_network_acls_*`, `storage_network_rules_*`) rather than attributes on the `key_vault`/`storage` objects. Keep security-relevant defaults flat.

**An unresolvable value does not automatically fail — it depends on the check's base class.** This file previously generalised "`coalesce()` via a `local` → fail" from CKV_AZURE_35. That generalisation is wrong:

- Checks deriving from `BaseResourceValueCheck` call `_is_variable_dependant()` *before* the equality test and return **UNKNOWN**, which is neither a pass nor a failure.
- `CKV_AZURE_35` fails instead only because its check body is a bare string equality with no variable guard.

Measured when v3.0.0 introduced `coalesce(var.key_vault_purge_protection_enabled, var.environment == "production")`: CKV_AZURE_110 moved PASSED → UNKNOWN, CKV_AZURE_42 stayed PASSED, and the run went **0 failed → 0 failed**. CI stayed green with no skip added. The real cost is silent: a check that used to be enforced simply stops being evaluated.

**A partial render makes results depend on graph size.** Checkov stops its variable-render loop early once `RENDER_EDGES_DUPLICATE_PERCENT` (default 90) of edges repeat for `RENDER_EDGES_DUPLICATE_ITER_COUNT` (default 4) iterations. Measured with 3.3.19 in v4.1.0: adding the MySQL alert locals to `wordpress-site` left `storage_network_rules_default_action` unresolved and failed CKV_AZURE_35/36 on the storage account, with no storage change at all. `validate.yml` therefore sets `RENDER_EDGES_DUPLICATE_ITER_COUNT: "50"`. Rendered fully, both the previous `main` and the change pass CKV_AZURE_35/36, and both surface the same two findings that the partial render had left UNKNOWN. Both are suppressed inline on their one resource (`#checkov:skip=`), not in `validate.yml`'s list, so the checks still run on any other Key Vault or web app:

- **CKV_AZURE_110** (purge protection) renders the nonprod branch of the environment-aware default above: off in nonprod on purpose, on in production.
- **CKV_AZURE_214** (always on) is a false positive. `always_on` defaults to `true` at every layer, but Checkov cannot read the `optional(bool, true)` inside `var.app_service` (the object-attribute blindness above).
- **CKV_AZURE_53** (public network access for MySQL) is a false positive on the flexible server. The check reads `public_network_access_enabled`, which AzureRM 5 replaced with `public_network_access`, and the provider sets that to `Disabled` itself when `delegated_subnet_id` and `private_dns_zone_id` are both given, as `modules/database` does. Checkov 3.3.29 (the action bump in #125) started reporting it: 40 passed, 1 failed, on `azurerm_mysql_flexible_server.main`. It is skipped inline on that resource, so the check stays active for any other flexible server.

Set the same variable locally, or local results will not match CI.

**So: measure, don't assume.** Run checkov `-d .` from the repo root (never `-d modules/<x>` alone — the at-risk instance is the one rendered through the `module` call, and Checkov reports only that nested instance) before and after, and diff the failed-check sets. Do not pre-emptively add a skip.

Terraform itself has the same indirection, with a sharper consequence: an `optional()` default is substituted **before** the value reaches any `coalesce()`, so `coalesce(var.database.backup_retention_days, ...)` can never see `null` while that attribute declares `optional(number, 7)`. Any environment-aware default written that way is dead code. Leave the object attribute's default off and select in the `*_config` local.

## Network Posture

Key Vault and Storage **deny public data-plane access by default**. Two consequences that break deploys if unhandled:

- **Terraform is not a trusted Azure service.** Its data-plane calls create the Key Vault secrets, so they 403 unless the deploying principal is reachable — set `key_vault_network_acls_ip_rules` to the runner's egress IP, or `key_vault_public_network_access_enabled = true`. The site's App Service subnet is allow-listed automatically (it carries the `Microsoft.KeyVault` service endpoint), so Key Vault references keep resolving.
- **Media stays on `/home` by default, and the module installs no plugin.** The `MICROSOFT_AZURE_*` app settings configure no plugin the image ships; they exist so an operator can install and configure a Blob offload plugin. If you install one that points media URLs at `<account>.blob.core.windows.net`, browsers fetch media from Azure directly, bypassing the CDN, from IPs that cannot be allow-listed. Then, unless the blob endpoint is fronted by a CDN custom domain, set `storage_network_rules_default_action = "Allow"`. With no such plugin, `"Deny"` is viable: the scheduled App Service backup reaches the account over the app subnet.

`key_vault_public_network_access_enabled` drives **only** `network_acls.default_action` — the module never sets the ARM-level `public_network_access_enabled` argument. This is a firewall on a live public endpoint, not a private-endpoint configuration, so IP rules and service-endpoint subnets apply normally.

When `cdn_provider = "cloudflare"`, Cloudflare's live IPv4 egress ranges are added to the storage allow-list via `data.cloudflare_ip_ranges`. IPv6 is omitted deliberately: Azure Storage IP rules are IPv4-only and also reject `/31`–`/32` prefixes.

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

## Composition vs Standalone Modules

`modules/wordpress-site` does **not** instantiate `modules/monitoring`. It creates the Log Analytics Workspace and Application Insights inline so the App Insights connection string is available for Key Vault before App Service exists. Consequences:

- The standalone `monitoring` module enforces a production floor of `max(var.retention_days, 90)`; the composition applies its own environment-aware default with **no floor**.
- Changes to `modules/monitoring` do not affect consumers of `wordpress-site`.
- The composition's alerts are its own as well: three baseline metric alerts in `main.tf` and, from v4.1.0, the
  opt-in availability tests and the `monitoring.alerts` families (MySQL, 5xx rate, health check, Resource Health)
  in `monitoring.tf`. Every one of them routes through `local.alert_action_group_ids` (the site action group plus
  `extra_action_group_ids`). `monitoring.alerts.db_failure_threshold`, dead code before v4.1.0, now feeds the
  MySQL `aborted_connections` alert.

`modules/database` similarly has a `null_resource` guard rejecting Burstable SKUs in production, but the composition hardcodes `enforce_production_sku = false`, so that guard is unreachable through `wordpress-site`.

## Verifying a Change Without Azure Credentials

Committed plan-only suites live in each module's `tests/` directory. Run them with
Terraform 1.9.8 after `terraform init -backend=false`, for example
`terraform -chdir=modules/wordpress-site test`. CI runs these in the consumer-version
matrix. Every provider used by a suite must be mocked, including `azapi` even though
it remains only as a provider requirement. Mocks require Terraform 1.7 or newer; the
modules' supported CLI floor is unchanged. Test execution needs no credentials or
provider API calls; initialization may download providers unless a local mirror or
cache is already populated. See CONTRIBUTING.md for the all-module loop and mutation
checks that prove assertions catch inverted conditions.

A real `terraform plan` needs credentials (`modules/key-vault` has
`data "azurerm_client_config"`). Two additional techniques help inspect changes
without cloud credentials:

**1. `terraform console` for expression semantics.** Run against the real module, not a copy, with `TF_DATA_DIR` pointed outside the repo. This is how you prove an environment-aware default actually fires:

```bash
export TF_DATA_DIR=<scratch>/tfdata
terraform -chdir=modules/wordpress-site init -backend=false
BASE="-var project_name=x -var site_name=x -var location=eastus \
      -var tenant_id=00000000-0000-0000-0000-0000000000aa -var custom_domain=x.example.com"
echo 'jsonencode({raw=var.<new_var>, resolved=local.<x>_config})' \
  | terraform -chdir=modules/wordpress-site console $BASE -var environment=production
```

Wrap in `jsonencode()` — bare `null` prints as a blank line and is easy to misread as "no output". Confirm the raw variable is `null` (or the `coalesce` fallback is dead code) and that an explicit `false` survives: `coalesce` skips `null` but **keeps `false` and `0`**, and skips `""`. Delete any `.terraform.lock.hcl` it leaves behind.

**2. `terraform test` with `mock_provider` for a real plan.** Mocks the whole credential surface — with `cdn_provider = "direct"` the only live data source in the tree is `data.azurerm_client_config.current`, so one `mock_data` block suffices. The strongest available proof of backward compatibility is a **before/after plan differential**: extract `origin/main` and your working tree with `git archive` (use `git stash create` for the latter, so both sides are extracted identically and line-ending differences don't show up as spurious diffs), drop a byte-identical fixture in each, share one `.terraform.lock.hcl`, and diff the `-verbose` output. An empty diff means no plan change.

Two constraints, both discovered the hard way:

- Either tier works as a fixture since v4.0.1 (`app_service = { sku_name = "B1" }` or `"S1"`). Through v4.0.0, `azurerm_key_vault_access_policy.staging_slot` counted on `module.app_service.staging_slot_principal_id != null`, which is unknown on a greenfield S\*/P\* plan, so every first S\*/P\* plan failed with `Invalid count argument` — real deploys too, not just mocks. It now counts on the SKU, mirroring `local.sku_supports_slots`. Measured on TF 1.9.8: S1 dedicated and S1 shared-plan plans pass, and a B1 plan is byte-identical before and after the fix.
- Guard against vacuous results: an empty diff between two *failures* is also empty. Assert exit code 0, grep that the resource was positively planned, and grep its actual attribute values. The fixture's names must pass the module's own validation (`project_name` 2–24 chars, `site_name` 2–22): with `site_name = "x"` both sides fail on variables before any plan, identically.

Limits worth stating in any report: these are greenfield **create** plans, so they prove identical planned *arguments*, not provider-side diffing against real state — and mocks bypass `PlanResourceChange`, so **`# forces replacement` is invisible**. ForceNew claims must be sourced from the provider docs, not from these plans.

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
# (TERRAFORM_VERSION_CONSUMER in validate.yml, 1.9.8 today). Repeat the loop with that binary:
# a module should pass on both. "Local CI parity" has the two-binary loop.

# Checkov — the Checkov job runs 3.4.5, from `runs.image` in the action.yml of the
# bridgecrewio/checkov-action tag validate.yml pins (v12.3141.0 today). Tags can move and the
# dependency-update bot bumps this one: re-read action.yml rather than trusting this number.
#   gh api 'repos/bridgecrewio/checkov-action/contents/action.yml?ref=<tag-from-validate.yml>' \
#     --jq '.content' | base64 -d | grep image:
# Install the pinned CLI with a suffix for parity. Push hooks additionally need a trusted checkov executable on PATH.
pipx install --suffix=@345 checkov==3.4.5
# The skip list is read from validate.yml, so it cannot drift from what CI skips;
# inline #checkov:skip comments on a resource apply on their own.
# The render setting mirrors validate.yml's env (see Static Analysis Constraints).
RENDER_EDGES_DUPLICATE_ITER_COUNT=50 checkov@345 -d . --framework terraform -o json \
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

The vendored v3.1.5 hooks require **Python 3.11 or newer**, PyYAML and jsonschema. Install the dependencies with `python -m pip install PyYAML==6.0.3 jsonschema==4.26.0`. Pre-commit validates the exact staged `scan-config.yaml`, even when the worktree differs. Pre-commit security scanners read staged index blobs; pre-push scanners read pushed object tips and their changed paths. SQLFluff still reads the working tree. Checkov configuration accepts only passive keys. Python and every scanner must resolve outside both the scanned and consumer checkouts; repository-local paths are refused even with `SCAN_ALLOW_TOOL_ERRORS=1`. Trusted executable configuration must resolve outside the checkout; Semgrep ruleset overrides may be registry references, staged files inside the checkout, or external paths. Pre-push uses one stdin reader to scan files changed by each pushed ref with Checkov and tflint. New refs compare with the destination remote default and fallback commit selection counts only that destination's remote-tracking refs; keep those refs current. Checkov scans selected files only; tflint retains the full immutable tree for context and filters findings to selected files. Uncommitted files and index contents cannot replace those bytes. Missing tools, invalid configuration, missing policies and unsafe tree entries now block scans. From v3.1.5 the PowerShell hooks that run on Windows also block when a scanner crashes or reports no exit code, so a broken local Trivy, Checkov or tflint install stops the commit or push until it is fixed.

Push snapshots require the tracked `.scanning/configs/.checkov.yaml`. Its exclusions mirror `validate.yml`'s single canonical `skip_check` list, and the settings job in `terraform-scan.yml` fails if they drift. The validation job also consumes this policy. When changing the canonical list, regenerate the mirror in the same change. `RENDER_EDGES_DUPLICATE_ITER_COUNT=50` must also be set locally for CI parity.

Provision tflint's reviewed `.hcl` configuration and plugin cache **outside this checkout**, then set absolute `SCAN_TFLINT_CONFIG` and `SCAN_TFLINT_PLUGIN_DIR` paths. The hook refuses repository-local executable configuration and failed plugin initialization. Copy `configs/azure/.tflint.hcl` from the pinned scanning release as an operator setup step; remove any `plugin_dir` setting before using it.

Use `global.local_hooks_enabled: false` only for intentional local work; push scans read it from each pushed object and staged configuration validation still runs. Do not commit this off-switch as part of a migration. `LEFTHOOK=0 git push` skips local scanners for an explicitly reported exception while retaining the metadata guard; CI remains authoritative. CI's shared scanning jobs and the local configuration-validation job explicitly select Python 3.11.

Module tests live in `modules/*/tests/` (see "Verifying a Change Without Azure Credentials"
above); shell and workflow regression tests live in `scripts/tests/`. Operational
runbooks are in `docs/operations/`.
