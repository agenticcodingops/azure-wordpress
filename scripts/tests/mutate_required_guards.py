#!/usr/bin/env python3
"""Put each known bug into a copy of the judge or a workflow and require a named test to catch it.

test_required_guards.py fails if the Required guards job stops failing closed. This shows the test can still see each
way that could happen. It follows mutate_review_guard.py: every row edits a temporary copy, nothing in the repository
is written, and it exits non-zero unless every row goes red.

A row whose anchor does not appear exactly once is NO-OP, a test that fails without the bug is BAD-BASELINE, a test
that errors instead of failing an assertion is MALFORMED, and a skipped test is SKIPPED, which fails on Linux, where
CI runs this.

Standard library only.
"""
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
TEST_FILE = "test_required_guards.py"
JUDGE = "scripts/required_guards.py"
VALIDATE = ".github/workflows/validate.yml"
HYGIENE = ".github/workflows/commit-hygiene.yml"

NEEDS = "NeedsTests."
RUN = "HygieneRunTests."
DRIFT = "DriftTests."
WIRING = "WorkflowWiringTests."
POLL = "PollingStepTests."

# (id, file, anchor, replacement, test). An anchor must appear exactly once.
ROWS = [
    # The jobs in `needs`.
    ("skipped-is-success", JUDGE, 'result = needs[guard]["result"] if guard in needs else "missing"',
     'result = (needs[guard]["result"] if guard in needs else "missing").replace("skipped", "success")', NEEDS + "test_a_guard_that_did_not_succeed_fails"),
    ("cancelled-is-success", JUDGE, 'result = needs[guard]["result"] if guard in needs else "missing"',
     'result = (needs[guard]["result"] if guard in needs else "missing").replace("cancelled", "success")', NEEDS + "test_a_guard_that_did_not_succeed_fails"),
    ("missing-guard-is-success", JUDGE, 'if guard in needs else "missing"', 'if guard in needs else "success"', NEEDS + "test_a_missing_guard_fails"),
    ("one-success-is-enough", JUDGE, "return lines, succeeded == len(rows) and not problems", "return lines, succeeded > 0 and not problems",
     NEEDS + "test_a_guard_that_did_not_succeed_fails"),
    ("exit-zero", JUDGE, "return 0 if passed else 1", "return 0", NEEDS + "test_a_guard_that_did_not_succeed_fails"),
    ("unreadable-input-passes", JUDGE, "file=sys.stderr)\n        return 1", "file=sys.stderr)\n        return 0", NEEDS + "test_input_it_cannot_read_fails"),
    # The Commit Hygiene run.
    ("missing-run-is-success", JUDGE, 'return "absent", f"no', 'return "success", f"no', RUN + "test_no_run_fails"),
    ("startup-failure-is-success", JUDGE, "    return result, where", '    return result.replace("startup_failure", "success"), where',
     RUN + "test_a_run_that_did_not_succeed_fails"),
    ("unfinished-run-is-success", JUDGE, 'return "pending", f"{where}', 'return "success", f"{where}', RUN + "test_a_run_unfinished_at_the_deadline_fails"),
    ("oldest-run-judged", JUDGE, "return max(matching", "return min(matching", RUN + "test_the_newest_run_decides"),
    ("first-listed-run-judged", JUDGE, 'return max(matching, key=lambda run: run["run_number"], default=None)', "return matching[0] if matching else None",
     RUN + "test_the_newest_run_decides"),
    ("any-commit", JUDGE, '        and run["head_sha"] == sha\n', "", RUN + "test_a_run_for_something_else_does_not_count"),
    ("any-event", JUDGE, '        and run["event"] == event\n', "", RUN + "test_a_run_for_something_else_does_not_count"),
    ("any-workflow", JUDGE, 'if run["path"] == HYGIENE_PATH\n        and run["event"]', 'if run["event"]', RUN + "test_a_run_for_something_else_does_not_count"),
    ("any-branch", JUDGE, "        and (not branch or run[\"head_branch\"] == branch)\n", "", RUN + "test_a_tag_push_does_not_answer_for_main"),
    ("polling-stops-early", JUDGE, 'return "completed" if run["status"] == "completed" else "pending"', 'return "completed"', RUN + "test_the_state_the_job_polls_on"),
    # Drift.
    ("drift-ignored", JUDGE, "succeeded == len(rows) and not problems", "succeeded == len(rows)", DRIFT + "test_a_different_needs_list_in_the_workflow_fails"),
    ("duplicate-need-ignored", JUDGE, "sorted(listed)", "sorted(set(listed))", DRIFT + "test_a_different_needs_list_in_the_workflow_fails"),
    ("context-drift-ignored", JUDGE, ', ("the needs context holds", sorted(needs))', ",", DRIFT + "test_an_unexpected_job_in_the_context_fails"),
    ("unreadable-needs-line", JUDGE, "    if not match:\n        raise JudgeError(f\"the {JOB} job must have one `needs: [a, b]` line\")\n",
     "    if not match:\n        return list(EXPECTED_NEEDS)\n", DRIFT + "test_a_needs_list_it_cannot_read_fails"),
    # The job.
    ("skipped-when-a-need-fails", VALIDATE, "    if: always()\n", "", WIRING + "test_the_job_always_runs_with_read_permissions_only"),
    ("inherited-permissions", VALIDATE, "    permissions:\n      contents: read\n      actions: read\n", "", WIRING + "test_the_job_always_runs_with_read_permissions_only"),
    ("push-run-judges-the-pr", VALIDATE, "'pull_request_target' || 'push'", "'push' || 'push'", WIRING + "test_the_job_asks_for_the_run_that_judges_with_mains_copy"),
    ("polls-once", VALIDATE, "if [ \"$state\" = completed ] || [ \"$SECONDS\" -ge \"$DEADLINE_SECONDS\" ]; then break; fi", "break",
     POLL + "test_it_waits_for_the_run_to_appear_and_finish"),
    ("api-error-ends-the-poll", VALIDATE, "trying again until the deadline.\"\n", "trying again until the deadline.\"\n              exit 0\n",
     POLL + "test_the_deadline_is_red"),
    ("judge-failure-swallowed", VALIDATE, '--needs "$NEEDS"', '--needs "$NEEDS" || true', POLL + "test_a_red_guard_is_red_through_the_step"),
    # Commit Hygiene.
    ("one-name-for-both-events", HYGIENE, "name: Commit Metadata (${{ github.event_name }})", "name: Commit Metadata",
     WIRING + "test_commit_hygiene_keeps_its_trigger_and_names_the_event"),
    ("the-prs-own-copy-judges", HYGIENE, "  pull_request_target:\n    types:", "  pull_request:\n    types:",
     WIRING + "test_commit_hygiene_keeps_its_trigger_and_names_the_event"),
]


def run_test(test_id, tree):
    done = subprocess.run([sys.executable, "-B", "-m", "unittest", "test_required_guards." + test_id], cwd=tree / "scripts" / "tests",
                          capture_output=True, text=True, timeout=120, check=False)
    last = done.stderr.strip().split("\n")[-1]
    if done.returncode == 0:
        return "SKIPPED" if "skipped=" in last else "GREEN"
    return "RED" if "failures=" in last and "errors=" not in last else "MALFORMED"


def main():
    linux = sys.platform.startswith("linux")
    pristine = {name: (ROOT / name).read_text(encoding="utf-8").replace("\r\n", "\n") for name in (JUDGE, VALIDATE, HYGIENE)}
    results, bad = [], []
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp)
        (tree / "scripts" / "tests").mkdir(parents=True)
        (tree / ".github" / "workflows").mkdir(parents=True)
        shutil.copyfile(HERE / TEST_FILE, tree / "scripts" / "tests" / TEST_FILE)
        for name, text in pristine.items():
            (tree / name).write_text(text, encoding="utf-8", newline="\n")
        for test_id in dict.fromkeys(row[4] for row in ROWS):
            outcome = run_test(test_id, tree)
            if outcome != "GREEN" and (linux or outcome != "SKIPPED"):
                bad.append("BAD-BASELINE " + test_id + " is " + outcome)
        for row, name, anchor, replacement, test_id in ROWS:
            text = pristine[name]
            if text.count(anchor) != 1:
                results.append((row, "NO-OP"))
                continue
            (tree / name).write_text(text.replace(anchor, replacement), encoding="utf-8", newline="\n")
            results.append((row, run_test(test_id, tree)))
            (tree / name).write_text(text, encoding="utf-8", newline="\n")
    for row, outcome in results:
        print(f"{outcome:10} {row}")
    for line in bad:
        print(line)
    red = sum(outcome == "RED" for _, outcome in results)
    skipped = sum(outcome == "SKIPPED" for _, outcome in results)
    wrong = len(results) - red - skipped
    print(f"VERDICT: {red}/{len(results)} red, {skipped} skipped, {wrong} not red, {len(bad)} bad baselines")
    return 1 if wrong or bad or (linux and skipped) else 0


if __name__ == "__main__":
    sys.exit(main())
