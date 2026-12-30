#!/usr/bin/env python3
"""Judge the guards behind the "Required guards" job in .github/workflows/validate.yml. Fail closed.

A pull request can look green when a guard never ran: GitHub counts a job skipped by its own `if` as passing, and a
Commit Hygiene run that ends in startup_failure creates no check at all. This script passes only when every expected
guard reports exactly `success`:

- each job in EXPECTED_NEEDS, from the job's `needs` context;
- the newest Commit Hygiene run for the head commit, found by workflow path, event and head SHA. Never by check name:
  the push run judges with the branch's own copy of the workflow, so a name it can post proves nothing.

It also fails on drift, when the job's `needs` list in validate.yml, the `needs` context and EXPECTED_NEEDS differ.

    required_guards.py state   print absent, pending or completed for the newest matching run (the job polls on this)
    required_guards.py judge   print one line per guard and the count; exit 1 unless every guard succeeded

Pure logic over its arguments and two files: no network. Standard library only.
"""
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github" / "workflows" / "validate.yml"
JOB = "required-guards"
EXPECTED_NEEDS = ("review-guard", "scan-config", "module-test-runs")
HYGIENE = "commit-hygiene"
HYGIENE_PATH = ".github/workflows/commit-hygiene.yml"


class JudgeError(Exception):
    """An input this script cannot read. Always a failure."""


def workflow_needs(text):
    """The job ids in the aggregate job's `needs`, read from the workflow text.

    Accepts one form, `needs: [a, b]` on one line, and refuses anything else, so an edit this cannot read is red."""
    lines = text.replace("\r\n", "\n").split("\n")
    starts = [i for i, line in enumerate(lines) if line.rstrip() == "  " + JOB + ":"]
    if len(starts) != 1:
        raise JudgeError(f"expected one {JOB} job in the workflow, found {len(starts)}")
    found = []
    for line in lines[starts[0] + 1:]:
        if line.strip() and len(line) - len(line.lstrip()) <= 2:
            break
        if line.startswith("    needs:"):
            found.append(line.rstrip())
    match = re.fullmatch(r"    needs: \[([\w-]+(?:, [\w-]+)*)\]", found[0]) if len(found) == 1 else None
    if not match:
        raise JudgeError(f"the {JOB} job must have one `needs: [a, b]` line")
    return match.group(1).split(", ")


def newest_run(runs, event, sha, branch=""):
    """The newest Commit Hygiene run for this event and commit, or None. A branch, when given, must match too."""
    matching = [
        run for run in runs
        if run["path"] == HYGIENE_PATH
        and run["event"] == event
        and run["head_sha"] == sha
        and (not branch or run["head_branch"] == branch)
    ]
    return max(matching, key=lambda run: run["run_number"], default=None)


def run_state(run):
    if run is None:
        return "absent"
    return "completed" if run["status"] == "completed" else "pending"


def judge_run(run, event, sha):
    """(result, reason) for the Commit Hygiene run. Only `success` passes."""
    state = run_state(run)
    if state == "absent":
        return "absent", f"no {event} run of {HYGIENE_PATH} is listed for {sha}"
    where = f"{event} run {run['id']} on {sha}"
    if state == "pending":
        return "pending", f"{where} was still {run['status']} at the deadline"
    result = run["conclusion"] or "no conclusion"
    if result == "startup_failure":
        where += ": GitHub refused to start it, so nothing was checked. See .claude/rules/commit-guard.md"
    return result, where


def judge_needs(needs):
    """(guard, result, reason) for each expected job. A job that is not in the context is missing."""
    rows = []
    for guard in EXPECTED_NEEDS:
        result = needs[guard]["result"] if guard in needs else "missing"
        rows.append((guard, result, "job result in this workflow run"))
    return rows


def drift(listed, needs):
    """One line for each way the workflow's list or the context differs from EXPECTED_NEEDS."""
    problems = []
    for name, got in (("validate.yml lists", sorted(listed)), ("the needs context holds", sorted(needs))):
        if got != sorted(EXPECTED_NEEDS):
            problems.append(f"{name} {got}, this script expects {sorted(EXPECTED_NEEDS)}")
    return problems


def judge(needs, listed, run, event, sha):
    """(lines to print, passed)."""
    rows = judge_needs(needs) + [(HYGIENE, *judge_run(run, event, sha))]
    problems = drift(listed, needs)
    succeeded = sum(result == "success" for _, result, _ in rows)
    lines = [f"{'PASS' if result == 'success' else 'FAIL'} {guard}: {result} ({reason})" for guard, result, reason in rows]
    lines += ["DRIFT " + problem for problem in problems]
    lines.append(f"Required guards: {succeeded} succeeded of {len(rows)} expected, {len(problems)} drift")
    return lines, succeeded == len(rows) and not problems


def read_runs(path):
    """The runs in a saved API response. A file that was never written means no response was ever read."""
    if not Path(path).exists():
        return []
    return json.loads(Path(path).read_text(encoding="utf-8"))["workflow_runs"]


def main(argv=None):
    parser = argparse.ArgumentParser(description="Judge the Required guards job.")
    parser.add_argument("command", choices=("state", "judge"))
    parser.add_argument("--runs", required=True, help="saved response of the workflow runs API")
    parser.add_argument("--event", required=True)
    parser.add_argument("--sha", required=True)
    parser.add_argument("--branch", default="", help="the run's branch; a tag push can share the commit")
    parser.add_argument("--needs", default="{}", help="the needs context as JSON")
    parser.add_argument("--workflow", default=str(WORKFLOW))
    args = parser.parse_args(argv)
    try:
        run = newest_run(read_runs(args.runs), args.event, args.sha, args.branch)
        if args.command == "state":
            print(run_state(run))
            return 0
        listed = workflow_needs(Path(args.workflow).read_text(encoding="utf-8"))
        lines, passed = judge(json.loads(args.needs), listed, run, args.event, args.sha)
    except (JudgeError, OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        print(f"::error::Required guards could not judge its input: {type(error).__name__}: {error}", file=sys.stderr)
        return 1
    print("\n".join(lines))
    if not passed:
        print("::error::" + "; ".join(line for line in lines if not line.startswith("PASS")))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
