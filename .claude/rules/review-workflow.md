---
paths:
  - ".github/workflows/claude*.yml"
  - "scripts/tests/test_review_comment_guard.py"
  - "scripts/tests/mutate_review_guard.py"
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../CLAUDE.md) or the files its index lists.

**`claude-review` was failing on every PR — an expired `CLAUDE_CODE_OAUTH_TOKEN`, not the workflow.
Resolved 2026-08-02 by rotating the secret; it has been green since.** If you are reading a red
`claude-review` on an older PR, that is the pre-rotation window, not a regression from your change.
At the time of those failures (through 2026-08-02), `main` had no branch protection, so nothing gated those PRs and they merged red. As read on 2026-11-24, an active repository ruleset now requires 31 status checks on `main`.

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
