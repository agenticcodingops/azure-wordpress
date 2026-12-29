# Weekly dependency updates

Both schedules request Monday **06:00 UTC**; GitHub can delay scheduled runs.
This repository follows the shared dependency-update template and the org-wide
plan tracked here by [#144](https://github.com/agenticcodingops/azure-wordpress/issues/144).
The freshness caller also supports manual dispatch. Its workflow and script
checkout pin public auto-code-scanning `b19e80c3098b91552ae32d706c60591eaa54db9b`
(v3.2.0). This change schedules reporting; it changes no application pin.

**2026-12-25.** Adopted v3.1.7. Its strict Checkov hook counts a failed check
with no severity as HIGH. Local pushes use the regular Checkov hook, and CI
gates the reusable scan report. Neither invokes the strict hook.

**2026-12-29.** Adopted v3.2.0. The hosted scan now reports a finding that a pull
request hides with a `trivy:ignore`, `tfsec:ignore` or `tflint-ignore` comment.
Comments that are already on `main` stay approved. This repository has one:
`tflint-ignore` in `modules/dns-zones/variables.tf`. The Trivy job may now run for
40 minutes and the TFLint job for 25. The caller needs no new input or permission.
The new `semgrep_hook_exclude` option is not used, because no Semgrep hook runs here.

## Inventory and coverage

Inventory measured on 2026-11-09. Dependabot does not recurse. The configuration
has 15 entries: GitHub Actions at `/`, and Terraform at every directory below.

| Terraform directory | Readable manifests |
|---|---|
| `/` | Existing root entry retained; `versions.tf` is empty today |
| `/modules/wordpress-site`, `/modules/shared-infrastructure` | Inline provider constraints in `main.tf` |
| `/modules/app-service`, `/modules/cloudflare`, `/modules/database`, `/modules/dns-zones`, `/modules/front-door`, `/modules/key-vault`, `/modules/monitoring`, `/modules/networking`, `/modules/storage` | Each directory's `versions.tf` |
| `/examples/basic-site`, `/examples/multi-site` | Providers and versioned module sources in `main.tf` |

There are no tracked npm, Composer, Python package, container-build, or pre-commit
manifests. Python scripts alone are not pip manifests. Provider lock files are
ignored; local module sources are not independent registry dependencies.

| Surface | Selection and coverage |
|---|---|
| Active Actions | Dependabot reads workflows: checkout v7/v7.0.1, setup-terraform v4.0.1, setup-opentofu v2.0.2, Checkov action v12.3136.0, terraform-docs action v1.4.1, setup-python v5.6.0, release action v5.0.0, and reusable scan/fix callers v3.2.0. Majors arrive separately. |
| Review action | v1.0.276 in both review workflows, each with an explicit `--permission-mode` (the action defaults to auto mode from v1.0.276); unconditionally ignored by Dependabot. Freshness checks SHA/tag comments. The older action selection in `scan-config.yaml` has its own freshness entry because it serves a separate fix-loop role. |
| Platform copies | Freshness compares scan/fix `uses`, both ref-input spellings, comments, runner/config header, and current guidance. Vendored `hooks/`, shared scripts and schemas move together when upgrading the platform. It does not verify their bytes. |
| Terraform CLI | 1.17.2 in `.terraform-version`, validation env and active guidance; freshness compares upstream releases and mirrors. A second Validate job runs the consumer's 1.9.8 (`TERRAFORM_VERSION_CONSUMER`), a `minimum` entry of its own that moves when the consumer does. Compatibility floors in HCL/README are a separate `minimum` entry, and the patch of that floor which the third Validate job runs (`TERRAFORM_VERSION_FLOOR`) is another, because it need not equal the declared `x.y.0`. All CLI/provider changes are operator-owned. |
| OpenTofu CLI | 1.13.13 (`OPENTOFU_VERSION`) and 1.6.3 (`OPENTOFU_VERSION_FLOOR`) in the validation env, for `init` and `validate` only. Freshness compares the first with upstream releases. The second is a `minimum` entry that moves with `required_version`. |
| Scanner/tool guidance | Freshness checks terraform-docs 0.20.0, Checkov guidance 3.4.17 and the validation action mirror, Semgrep container guidance 1.185.0, and local tflint rulesets 0.15.0/0.32.0. Existing guidance/action drift remains visible. The Checkov engine bundled by its action must be read from upstream `action.yml`, not inferred from the action version. |
| Script-installed dependencies | PyYAML 6.0.3 and jsonschema 4.26.0 in workflows and installation guidance are freshness entries. The manifest also records Python 3.11 and Lefthook 1.6.0 as compatibility selections. No exact local Gitleaks, Trivy or tflint installation version is pinned here; their platform-provided versions belong to the platform release. The Gitleaks CI job is separate: `.github/workflows/gitleaks.yml` downloads a pinned, checksum-verified CLI (8.30.1). Neither Dependabot nor the freshness manifest tracks that pin, so move its version and checksum together by hand. |
| Containers/runtimes | The Semgrep digest is a manual reminder, separate from its version comment. WordPress image series 8.3 and MySQL 8.0.21 defaults are manual reminders with mirror checks. Neither tool validates MCR image builds, authenticates digests, or checks Azure's supported service catalog. Follow the image and database runbooks. |
| Review service and runners | The review model/API identifiers, REST API date, and `ubuntu-latest` labels are manual reminders. Release APIs do not validate model availability or hosted image contents. |
| Neither: deliberate gaps | Historical changelog/upgrade evidence, example release tags and this module's own release numbers are release-managed or historical. Vendored provenance headers (verified byte-for-byte during platform upgrades), generated README provider mirrors, Bash/Python prose floors outside the explicit runtime entry, scanner rule registries, local PATH installations and transitive action-installed CLIs/SDKs require deliberate review. No freshness claim is made for these. The rolling report cannot prove a version/digest pair or installed scanner contents. |

The manifest has 27 entries. `minimum` reports compatibility selections without
calling them outdated installations. `manual` keeps a selection visible and
compares mirrors; it performs no upstream validation. This inventory is a dated
snapshot, not another executable version mirror.

## Preconditions and ownership

Keep the existing provider-major ignore and its explanation in every Terraform
entry: "The composition module and its sub-modules must move provider majors
together. This tool bumps one directory at a time, so a major update of a single
directory can never resolve."

The review-action precondition in `CLAUDE.md` is: "Re-measure with that probe before
loosening the guard or bumping the action pin". Its bundled CLI and the review
guard must be tested together. Dependabot ignores `anthropics/claude-code-action`
unconditionally, including when it is absent from future callers.

Other existing procedures still apply: "re-read action.yml rather than trusting
this number" for Checkov; "renew the digest deliberately" for Semgrep;
"Production runs a dated tag you have already run in nonprod" in the
[image-tag policy](operations/image-tag-policy.md); and "Rehearse it on a restored
copy and take an on-demand backup first" for MySQL. The manifest quotes these
preconditions; it does not carry them out or authorize a bump.

Patch/minor updates group per ecosystem/directory, with `chore(deps)` commits and
the `dependencies` label. Majors match no group; Terraform majors remain ignored.
The label was absent during adoption. The operator creates it; this PR changes
no labels or settings. The previous ecosystem-specific labels are removed from
the configuration, and the composition entry's PR limit changes from three to five.

Automated update PRs do not trip the Commit Metadata checks: they reject only
AI-assistant attribution, and the update bot is not an AI assistant. The pull
request check and `Required guards` are required on these PRs too. Review
workflows skip dependency-bot PRs, so the orchestrator arranges an independent
current-head review when triaging an update.

This is a production repository. The operator merges these adoption and platform
upgrade PRs. Under the org-wide plan, eligible Actions/scanner patch/minor updates
need a substantive clean current-head review, green checks, and at least 15 minutes
since the push. Majors, Terraform CLI/providers, language runtimes, production-facing
workflows and re-measure preconditions stay with the operator. An operator-owned
member holds the entire group. Do not infer merge permission from an empty
precondition. Close out each update by merging or deliberately declining it.

```mermaid
flowchart LR
    Monday[Monday 06:00 UTC] --> Updates[Dependency update PRs]
    Monday --> Report[Hand-kept pins and PRs older than seven days]
    Updates --> Review[Review current head and preconditions]
    Report --> Review
    Review --> Operator[Operator merges production changes]
```

## Verify and extend

Run the shared template's `python -I dependency-updates/check.py TARGET` from its
reviewed external checkout. It must exit 0. It compares the common block and
caller, not manifest-directory coverage. Run `actionlint` on the caller and
validate the JSON against the schema at its pinned public SHA.

Preview with Python 3.11+ and a token supplied only through `GITHUB_TOKEN`:

```bash
GITHUB_TOKEN="$(gh auth token)" python -I -c \
  'import runpy, sys; from pathlib import Path; script = Path(sys.argv.pop(1)).resolve(); sys.path.insert(0, str(script.parent)); runpy.run_path(str(script), run_name="__main__")' \
  "$PLATFORM/scripts/pin_freshness.py" --root "$TARGET" \
  --repository agenticcodingops/azure-wordpress --dry-run
```

Use a separate reviewed checkout of the caller's exact v3.2.0 SHA as `PLATFORM`.
The preview prints the complete report without writing an issue. Outdated pins
and drift exit 0, lookup/extraction failures exit 1, and configuration errors
exit 2. Preserve failures in review evidence.

After merge the operator dispatches the first write run; a dry run proves no
scheduled run or issue write. Keep the rolling issue open: v3.2.0 preserves its
state and does not reopen a closed issue. Successful runs replace its body, so
put durable discussion in comments.

Add an entry for every new manifest directory. Add every active hand-kept pin
and mirror to the JSON with context-specific extraction patterns and verbatim
preconditions. Give manual selections a `review_reason`, record unsupported
sources explicitly, and move both caller SHAs together with the reviewed template.
See the public [pin guide](https://github.com/agenticcodingops/auto-code-scanning/blob/b19e80c3098b91552ae32d706c60591eaa54db9b/docs/PIN-FRESHNESS.md).
