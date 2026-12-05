---
paths:
  - ".githooks/**"
  - ".github/workflows/commit-hygiene.yml"
  - "release-please-config.json"
  - "scripts/tests/attribution-guard.test.sh"
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../CLAUDE.md) or the files its index lists.

## Commit Metadata Guard (.github/workflows/commit-hygiene.yml)

Policy, prohibited items and setup live in [AGENTS.md](../../AGENTS.md). What follows is the
repo-specific behaviour it does not cover.

**It is a deny list.** The hooks and the workflow reject an AI assistant (`AI_NAMES`,
`PERSON_NAMES` and `MODEL_ERE` in `.githooks/branding-guard.sh`) as author, committer or
credited co-author, and the PR check also rejects an AI byline in the PR body. Every other identity passes: the local
maintainer, GitHub's web-flow merges (`noreply@github.com`), the release-please commits, the
orchestrator machine user, the fix-loop bot, the dependency-update bot and the code-quality
bots. No address list needs maintaining. `commit-msg` additionally requires a local commit's
author and committer to equal `git config user.name` / `user.email` exactly, so a local commit
cannot claim another identity; `pre-push` and CI check only the deny list.

**The PR check cannot be weakened from inside the PR.** It runs on `pull_request_target`, which
takes the workflow and the guard from `main` and reads the PR's commits and body only as
data. Two consequences: a PR that edits any of those files is judged by
`main`'s version until it merges, and the PR that introduced the workflow had no PR check at all
(only the advisory push run). Never add a step to that workflow that checks out or executes the
PR head — under `pull_request_target` that is the classic privileged-checkout hole.

**Branch protection is what closes direct pushes to `main` — keep it on.** Push runs take
everything from the pushed revision, the workflow file included, so a direct push could weaken
the guard or the workflow and be judged by its own weakened copy. No workflow
change can close that. As read on 2026-11-24, the active repository ruleset requires 31 status checks: Format Check, Checkov, Documentation, semgrep/ci, the 11 `Validate (modules/<name>)` checks, the 11 `Validate on consumer Terraform (modules/<name>)` checks, and five `terraform-scan` jobs (Setup Scanning Tools, Trivy IaC Scan, Checkov Policy Scan, TFLint Scan and Aggregate Results). Do not add the scan's Snyk IaC Scan (Optional), Upload SARIF, Upload Metrics or PR Comment jobs: they are optional or only report results, so they are not gates. GitHub counts a job skipped by its own `if` as passing, but a required check that is never reported, for example because its workflow did not run, leaves the PR waiting. As read on 2026-11-13, two layers on the default branch require a PR:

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

**Automated sources pass.** The dependency-update bot's commits, and the
`Co-authored-by: dependabot[bot]` trailer GitHub's squash merge adds, name no AI assistant, so
its PRs and their merges pass; the exact-identity exemption that used to cover them is gone.
The same holds for the fix-loop bot (`auto-code-scanning-autofix[bot]`) and the trailer a
squash merge of its commits adds. `release-please-config.json` still sets a neutral
`pull-request-header` and `pull-request-footer`; they were added when the guard scanned all PR
text (#132, #133) and are now only a style choice.

**Branches cut before the guard fail it.** Their commits carry the old AI attribution
trailers (`feat/scm-network-posture` has four). They fail Commit Hygiene until reworded.

**Hooks vanish on those same branches.** `core.hooksPath` is per clone, not per branch. Check
out a branch without `.githooks/` and git runs **no** hooks — not the guard, not lefthook —
silently. Merge `main` into it before committing there. Do not unset `core.hooksPath` to get
lefthook back: that trades the metadata guard for the scanners, and AGENTS.md forbids it.

**`commit-msg` treats `#` lines as comments; `pre-push` and CI do not.** In the editor buffer
those lines really are comments — they include the branch name and the staged-file list — but
`git commit -m` stores them verbatim. An AI trailer written as `# Co-authored-by: ...` therefore
passes `commit-msg` and is caught at push.
