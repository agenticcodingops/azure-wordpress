"""The judge behind the "Required guards" job, and the workflow wiring it depends on.

Every way a guard can fail to succeed must be red here. The polling step is extracted from validate.yml and, on Linux,
run in real bash against a stub gh, so the step that ships is the step that is tested.

Standard library only.
"""
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
JUDGE = ROOT / "scripts" / "required_guards.py"
VALIDATE = ROOT / ".github" / "workflows" / "validate.yml"
HYGIENE = ROOT / ".github" / "workflows" / "commit-hygiene.yml"
IS_LINUX = sys.platform.startswith("linux")

spec = importlib.util.spec_from_file_location("required_guards", JUDGE)
guards = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guards)

SHA = "0123456789abcdef0123456789abcdef01234567"
OTHER_SHA = "89abcdef0123456789abcdef0123456789abcdef"
EVENT = "pull_request_target"
NEEDS = ("review-guard", "scan-config", "module-test-runs")


def read(path):
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


def hygiene_run(number=10, conclusion="success", status="completed", **changes):
    return {"id": 1000 + number, "run_number": number, "path": ".github/workflows/commit-hygiene.yml", "event": EVENT,
            "head_sha": SHA, "head_branch": "feature/x", "status": status, "conclusion": conclusion, **changes}


def needs_context(**results):
    return {name: {"result": results.get(name.replace("-", "_"), "success"), "outputs": {}} for name in NEEDS}


def job_text(text, job):
    """One job's lines, up to the next line indented by two spaces or less."""
    lines = text.split("\n")
    start = lines.index("  " + job + ":")
    end = next((i for i, line in enumerate(lines[start + 1:], start + 1) if re.match(r" {0,2}\S", line)), len(lines))
    return "\n".join(lines[start:end])


class JudgeCase(unittest.TestCase):
    def run_main(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = guards.main(list(args))
        return code, out.getvalue() + err.getvalue()

    def judge(self, needs=None, runs=None, workflow=None, event=EVENT, branch=""):
        """Run the judge the way the job does. runs=None means no API response was ever saved."""
        with tempfile.TemporaryDirectory() as tmp:
            runs_file = Path(tmp, "runs.json")
            if runs is not None:
                runs_file.write_text(json.dumps({"workflow_runs": runs}), encoding="utf-8")
            workflow_file = Path(tmp, "validate.yml")
            workflow_file.write_text(read(VALIDATE) if workflow is None else workflow, encoding="utf-8")
            return self.run_main("judge", "--runs", str(runs_file), "--event", event, "--sha", SHA, "--branch", branch,
                                 "--needs", json.dumps(needs_context() if needs is None else needs),
                                 "--workflow", str(workflow_file))

    def assert_red(self, result, *words):
        code, output = result
        self.assertEqual(code, 1, output)
        for word in words:
            self.assertIn(word, output)


class NeedsTests(JudgeCase):
    def test_all_success_passes(self):
        code, output = self.judge(runs=[hygiene_run()])
        self.assertEqual(code, 0, output)
        self.assertIn("Required guards: 4 succeeded of 4 expected, 0 drift", output)

    def test_a_guard_that_did_not_succeed_fails(self):
        for guard in NEEDS:
            for result in ("failure", "cancelled", "skipped", ""):
                with self.subTest(guard=guard, result=result):
                    needs = needs_context(**{guard.replace("-", "_"): result})
                    self.assert_red(self.judge(needs, [hygiene_run()]), f"FAIL {guard}: {result}", "3 succeeded of 4 expected")

    def test_a_missing_guard_fails(self):
        for guard in NEEDS:
            with self.subTest(guard):
                needs = needs_context()
                del needs[guard]
                self.assert_red(self.judge(needs, [hygiene_run()]), f"FAIL {guard}: missing", "3 succeeded of 4 expected")

    def test_input_it_cannot_read_fails(self):
        self.assert_red(self.judge({"review-guard": {}, "scan-config": {}}, [hygiene_run()]), "could not judge")
        self.assert_red(self.judge([], [hygiene_run()]), "FAIL review-guard: missing")
        self.assert_red(self.judge(runs=[{"id": 1}]), "could not judge")


class HygieneRunTests(JudgeCase):
    def test_no_run_fails(self):
        for runs in (None, []):
            with self.subTest(runs=runs):
                self.assert_red(self.judge(runs=runs), "FAIL commit-hygiene: absent", "3 succeeded of 4 expected")

    def test_a_run_that_did_not_succeed_fails(self):
        for conclusion in ("startup_failure", "failure", "cancelled", "skipped", "neutral", "timed_out", "action_required", "stale"):
            with self.subTest(conclusion):
                self.assert_red(self.judge(runs=[hygiene_run(conclusion=conclusion)]), f"FAIL commit-hygiene: {conclusion}")

    def test_a_run_unfinished_at_the_deadline_fails(self):
        for status in ("queued", "in_progress", "waiting", "requested", "pending"):
            with self.subTest(status):
                self.assert_red(self.judge(runs=[hygiene_run(status=status, conclusion=None)]), "FAIL commit-hygiene: pending", status)

    def test_a_run_for_something_else_does_not_count(self):
        others = {
            "another commit": {"head_sha": OTHER_SHA},
            "the push run": {"event": "push"},
            "another workflow": {"path": ".github/workflows/validate.yml"},
        }
        for name, change in others.items():
            with self.subTest(name):
                self.assert_red(self.judge(runs=[hygiene_run(**change)]), "FAIL commit-hygiene: absent")

    def test_the_newest_run_decides(self):
        old_red, new_green = hygiene_run(9, "failure"), hygiene_run(10)
        old_green, new_red = hygiene_run(9), hygiene_run(10, "failure")
        for order in (lambda runs: runs, lambda runs: runs[::-1]):
            code, output = self.judge(runs=order([old_red, new_green]))
            self.assertEqual(code, 0, output)
            self.assert_red(self.judge(runs=order([old_green, new_red])), "FAIL commit-hygiene: failure")
        self.assert_red(self.judge(runs=[old_green, hygiene_run(10, None, "queued")]), "FAIL commit-hygiene: pending")

    def test_a_tag_push_does_not_answer_for_main(self):
        main = hygiene_run(9, "failure", event="push", head_branch="main")
        tag = hygiene_run(10, event="push", head_branch="v1.2.3")
        self.assert_red(self.judge(runs=[main, tag], event="push", branch="main"), "FAIL commit-hygiene: failure")

    def test_the_state_the_job_polls_on(self):
        cases = [("absent", []), ("pending", [hygiene_run(status="queued", conclusion=None)]),
                 ("completed", [hygiene_run(conclusion="startup_failure")]),
                 ("pending", [hygiene_run(9), hygiene_run(10, None, "in_progress")])]
        for expected, runs in cases:
            with self.subTest(expected), tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp, "runs.json")
                path.write_text(json.dumps({"workflow_runs": runs}), encoding="utf-8")
                self.assertEqual(self.run_main("state", "--runs", str(path), "--event", EVENT, "--sha", SHA), (0, expected + "\n"))


class DriftTests(JudgeCase):
    LINE = "    needs: [review-guard, scan-config, module-test-runs]\n"

    def test_a_different_needs_list_in_the_workflow_fails(self):
        for line in ("    needs: [review-guard]\n", "    needs: [review-guard, scan-config, module-test-runs, docs]\n",
                     "    needs: [review-guard, review-guard, scan-config, module-test-runs]\n"):
            with self.subTest(line):
                self.assert_red(self.judge(runs=[hygiene_run()], workflow=read(VALIDATE).replace(self.LINE, line)),
                                "DRIFT validate.yml lists", "4 succeeded of 4 expected, 1 drift")

    def test_an_unexpected_job_in_the_context_fails(self):
        needs = {**needs_context(), "docs": {"result": "success", "outputs": {}}}
        self.assert_red(self.judge(needs, [hygiene_run()]), "DRIFT the needs context holds")

    def test_a_needs_list_it_cannot_read_fails(self):
        for line in ("", "    needs: review-guard\n", "    needs:\n      - review-guard\n      - scan-config\n", self.LINE * 2):
            with self.subTest(line):
                self.assert_red(self.judge(runs=[hygiene_run()], workflow=read(VALIDATE).replace(self.LINE, line)), "could not judge")
        self.assert_red(self.judge(runs=[hygiene_run()], workflow="jobs:\n"), "could not judge")


class WorkflowWiringTests(unittest.TestCase):
    """What the judge cannot see from inside the job."""

    def test_the_job_always_runs_with_read_permissions_only(self):
        job = job_text(read(VALIDATE), "required-guards")
        self.assertIn("\n    name: Required guards\n", job)
        self.assertIn("\n    if: always()\n", job)  # without it a failed need skips the job, which GitHub counts as passing
        self.assertIn("\n    permissions:\n      contents: read\n      actions: read\n    steps:\n", job)
        self.assertNotIn("continue-on-error", job)

    def test_the_poll_ends_before_the_job_times_out(self):
        job = job_text(read(VALIDATE), "required-guards")
        for line in ("    timeout-minutes: 20", '          POLL_SECONDS: "15"', '          DEADLINE_SECONDS: "900"'):
            self.assertIn("\n" + line + "\n", job)

    def test_the_tests_run_before_the_judge(self):
        job = job_text(read(VALIDATE), "required-guards")
        order = [job.index(part) for part in ("test_required_guards.py", "mutate_required_guards.py", "gh api")]
        self.assertEqual(order, sorted(order))

    def test_the_job_asks_for_the_run_that_judges_with_mains_copy(self):
        job = job_text(read(VALIDATE), "required-guards")
        for line in ("RUN_EVENT: ${{ github.event_name == 'pull_request' && 'pull_request_target' || 'push' }}",
                     "HEAD_SHA: ${{ github.event.pull_request.head.sha || github.sha }}",
                     "RUN_BRANCH: ${{ github.event_name == 'push' && github.ref_name || '' }}"):
            self.assertIn("          " + line + "\n", job)

    def test_commit_hygiene_keeps_its_trigger_and_names_the_event(self):
        text = read(HYGIENE)
        self.assertRegex(text, r"(?m)^on:\n  push:\n(?:    .*\n)+  pull_request_target:\n")
        self.assertNotRegex(text, r"(?m)^  pull_request:")
        job = job_text(text, "commit-metadata")
        self.assertIn("\n    name: Commit Metadata (${{ github.event_name }})\n", job)
        self.assertNotRegex(job, r"(?m)^    if:")  # a skipped job would post the PR check's name as passing
        self.assertNotRegex(job, r"(?m)^ +ref:")  # the checkout must stay on the default branch


class PollingStepTests(unittest.TestCase):
    """The "Judge the guards" step in real bash, with a stub gh that gives one answer per call.

    `sleep` only moves bash's SECONDS clock forward, so the deadline is reached without waiting and does not depend on
    how fast the machine is."""

    CLOCK = 'sleep() { SECONDS=$((SECONDS + $1)); }\n'

    def run_step(self, answers, deadline="900", needs=None):
        """`answers` holds one item per gh call, the last repeated: a list of runs, or None for a failed call."""
        if not IS_LINUX:
            self.skipTest("runs the step the way the Linux runner does")
        script = job_text(read(VALIDATE), "required-guards").split("- name: Judge the guards\n")[1].split("        run: |\n")[1]
        with tempfile.TemporaryDirectory() as tmp:
            for number, runs in enumerate(answers, 1):
                if runs is not None:
                    Path(tmp, f"answer-{number}").write_text(json.dumps({"workflow_runs": runs}), encoding="utf-8")
            Path(tmp, "count").write_text("0", encoding="utf-8")
            stub = Path(tmp, "gh")
            stub.write_text(
                "#!/usr/bin/env bash\n"
                f'want="repos/o/r/actions/workflows/commit-hygiene.yml/runs?event={EVENT}&head_sha={SHA}&per_page=100"\n'
                '[ "$#" = 2 ] && [ "$1" = api ] && [ "$2" = "$want" ] || { echo "unexpected gh call: $*" >&2; exit 99; }\n'
                'n=$(($(cat "$STUB/count") + 1)); echo "$n" > "$STUB/count"\n'
                f'[ "$n" -gt {len(answers)} ] && n={len(answers)}\n'
                'if [ -f "$STUB/answer-$n" ]; then cat "$STUB/answer-$n"; else echo "HTTP 502" >&2; exit 1; fi\n', encoding="utf-8")
            stub.chmod(0o700)
            env = {**os.environ, "PATH": tmp + os.pathsep + os.environ["PATH"], "STUB": tmp, "RUNNER_TEMP": tmp, "REPO": "o/r",
                   "NEEDS": json.dumps(needs_context() if needs is None else needs), "RUN_EVENT": EVENT, "HEAD_SHA": SHA,
                   "RUN_BRANCH": "", "POLL_SECONDS": "15", "DEADLINE_SECONDS": deadline}
            done = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", self.CLOCK + textwrap.dedent(script)],
                                  cwd=ROOT, env=env, capture_output=True, text=True, timeout=60, check=False)
            return done.returncode, done.stdout + done.stderr, int(Path(tmp, "count").read_text(encoding="utf-8"))

    def test_it_waits_for_the_run_to_appear_and_finish(self):
        queued = [hygiene_run(status="queued", conclusion=None)]
        code, output, calls = self.run_step([[], None, queued, [hygiene_run()]])
        self.assertEqual((code, calls), (0, 4), output)

    def test_it_stops_at_a_startup_failure(self):
        code, output, calls = self.run_step([[hygiene_run(conclusion="startup_failure")]])
        self.assertEqual((code, calls), (1, 1), output)
        self.assertIn("FAIL commit-hygiene: startup_failure", output)

    def test_the_deadline_is_red(self):
        cases = {"absent": [[]], "absent, the API never answered": [None], "pending": [[hygiene_run(status="queued", conclusion=None)]]}
        for name, answers in cases.items():
            with self.subTest(name):
                code, output, calls = self.run_step(answers, deadline="60")
                self.assertEqual(code, 1, output)
                self.assertGreater(calls, 1)
                self.assertIn("FAIL commit-hygiene: " + name.split(",")[0], output)

    def test_a_red_guard_is_red_through_the_step(self):
        code, output, _ = self.run_step([[hygiene_run()]], needs=needs_context(scan_config="failure"))
        self.assertEqual(code, 1, output)
        self.assertIn("FAIL scan-config: failure", output)


if __name__ == "__main__":
    unittest.main()
