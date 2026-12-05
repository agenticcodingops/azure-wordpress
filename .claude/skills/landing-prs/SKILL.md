---
name: landing-prs
description: "Use before stacking, retargeting, merging or squashing a pull request in this repo, recovering a stacked branch, or fixing release-please changelog entries."
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../../CLAUDE.md) or the files its index lists.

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
