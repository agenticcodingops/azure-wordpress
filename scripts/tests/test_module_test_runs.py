import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "module_test_runs.py"
WORKFLOW = SCRIPT.parents[1] / ".github/workflows/validate.yml"


class ModuleTestRuns(unittest.TestCase):
    def fixture(self, files):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        for module in ("a", "b"):
            (root / "modules" / module).mkdir(parents=True)
        for name, content in files.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
        return root

    def report(self, root, *args):
        return subprocess.run([sys.executable, SCRIPT, *args], cwd=root,
                              capture_output=True, text=True)

    def assert_counts(self, root, a, b):
        result = self.report(root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines()[2:], [f"| a | {a} |", f"| b | {b} |"])

    def test_summary_and_enforcement(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, content in {
                "modules/a/test-suites/a.tftest.hcl": '/* run "fake" {} */\nrun "first" {}',
                "modules/b/tests/b.tftest.hcl": 'run "other" { module { source = "../a" } }',
                "fixture/main.tf": 'module "a" { source = "../modules/a" }',
                "fixture/tests/x.tftest.hcl": 'run "wrapper" {}',
                ".terraform/tests/cache.tftest.hcl": 'invalid HCL',
            }.items():
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content)

            def report(*args):
                return subprocess.run([sys.executable, SCRIPT, *args], cwd=root,
                                      capture_output=True, text=True)

            result = report()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.splitlines()[2:], ["| a | 3 |", "| b | 0 |"])
            self.assertEqual(report("--require-tests").returncode, 1)
            (root / "modules/b/tests/own.tftest.hcl").write_text('run "own" {}')
            self.assertEqual(report("--require-tests").returncode, 0)

    def test_json_wrapper_forms(self):
        for modules in ({"target": {"source": "../modules/a"}},
                        [{"target": {"source": "../modules/a"}}],
                        {"target": [{"source": "../modules/a"}]}):
            with self.subTest(modules=modules):
                root = self.fixture({
                    "wrapper/main.tf.json": json.dumps({"module": modules}),
                    "wrapper/tests/run.tftest.hcl": 'run "wrapper" {}',
                })
                self.assert_counts(root, 1, 0)

    def test_overrides_replace_sources_in_terraform_order(self):
        root = self.fixture({
            "wrapper/z.tf": 'module "target" { source = "../modules/a" }',
            "wrapper/override.tf": 'module "target" { source = "../modules/b" }',
            # An override without source preserves it; normal files load first.
            "wrapper/z_override.tf.json": json.dumps({"module": {"target": {"count": 1}}}),
            "wrapper/tests/run.tftest.hcl": 'run "wrapper" {}',
            # Hidden configuration files are not loaded by Terraform.
            "wrapper/.ignored.tf": 'module "ignored" { source = "../modules/a" }',
        })
        self.assert_counts(root, 0, 1)

    def test_nested_wrappers_deduplicate_each_run(self):
        root = self.fixture({
            "middle/main.tf": 'module "a" { source = "../modules/a" }',
            "wrapper/main.tf": ('module "middle" { source = "../middle" }\n'
                                'module "middle_again" { source = "../middle" }'),
            "wrapper/tests/run.tftest.hcl": 'run "wrapper" {}',
        })
        self.assert_counts(root, 1, 0)

    def test_nested_test_directory_and_alternate_target(self):
        root = self.fixture({
            "wrapper/main.tf": 'module "a" { source = "../modules/a" }',
            "wrapper/testing/nested/run.tftest.hcl": ('run "wrapper" {}\n'
                'run "alternate" { module { source = "../modules/b" } }'),
        })
        self.assert_counts(root, 1, 1)

    def test_conventional_test_directory_beats_helper_config(self):
        for directory in ("tests", "test-suites"):
            with self.subTest(directory=directory):
                root = self.fixture({
                    "modules/a/main.tf": 'output "id" { value = "a" }',
                    f"modules/a/{directory}/nested/helper.tf": 'output "id" { value = "helper" }',
                    f"modules/a/{directory}/nested/check.tftest.hcl": 'run "root_a" {}',
                })
                self.assert_counts(root, 1, 0)

    def test_public_module_named_tests_is_not_a_test_directory(self):
        for module in ("tests", "test-suites"):
            with self.subTest(module=module):
                root = self.fixture({
                    f"modules/{module}/main.tf": 'output "id" { value = "public module" }',
                    f"modules/{module}/check.tftest.hcl": 'run "own" {}',
                })
                result = self.report(root)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.splitlines()[2:],
                                 ["| a | 0 |", "| b | 0 |", f"| {module} | 1 |"])

    def test_nested_conventional_directories_skip_empty_parent(self):
        root = self.fixture({
            "modules/a/main.tf": 'output "id" { value = "a" }',
            "modules/a/test-suites/tests/check.tftest.hcl": 'run "root_a" {}',
        })
        self.assert_counts(root, 1, 0)

    def test_hidden_files_are_not_credited_by_consumer_inventory(self):
        root = self.fixture({
            "modules/a/tests/.hidden.tftest.hcl": 'run "native_only" {}',
            "modules/b/tests/.hidden.tftest.hcl": 'run "native_only" {}',
        })
        self.assert_counts(root, 0, 0)
        self.assertEqual(self.report(root, "--require-tests").returncode, 1)
        for module in ("a", "b"):
            (root / f"modules/{module}/tests/visible.tftest.hcl").write_text('run "consumer_visible" {}')
        self.assert_counts(root, 1, 1)
        self.assertEqual(self.report(root, "--require-tests").returncode, 0)
        (root / "modules/a/tests/.invalid.tftest.hcl").write_text("invalid HCL")
        self.assertEqual(self.report(root, "--require-tests").returncode, 0)

    def test_cached_modules_are_not_public_inventory(self):
        root = self.fixture({
            "modules/a/tests/run.tftest.hcl": 'run "real" {}',
            "modules/.terraform/cache/invalid.tftest.hcl": 'invalid HCL',
            "wrapper/.terraform/invalid.tftest.hcl": 'invalid HCL',
        })
        self.assert_counts(root, 1, 0)

    def test_invalid_wrapper_and_cycles_fail_closed(self):
        for files in (
            {"wrapper/main.tf": 'module "a" { source = "../modules/a" }',
             "wrapper/duplicate.tf": 'module "a" { source = "../modules/b" }'},
            {"wrapper/main.tf": 'module "missing" { source = "../does-not-exist" }'},
            {"wrapper/main.tf": 'module "cycle" { source = "../middle" }',
             "middle/main.tf": 'module "cycle" { source = "../wrapper" }'},
        ):
            with self.subTest(files=files):
                root = self.fixture(files | {"wrapper/tests/run.tftest.hcl": 'run "wrapper" {}'})
                self.assertNotEqual(self.report(root).returncode, 0)

    def test_validate_reports_on_pr_and_main(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        for event in ("push", "pull_request"):
            self.assertRegex(text, rf"(?m)^  {event}:\n    branches: \[main\]")
        match = re.search(r"(?ms)^  module-test-runs:\n(.*?)(?=^  \S|\Z)", text)
        self.assertIsNotNone(match, "run reporting must be a Validate job")
        self.assertNotRegex(match.group(1), r"(?m)^    if:", "report on both workflow events")
        self.assertIn("--require-tests", match.group(1), "all modules gained tests in #211")

    @unittest.skipUnless(sys.platform.startswith("linux"), "executes the shipped Bash pipeline on Linux")
    def test_shipped_summary_pipeline_and_failure_status(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        command = re.search(r"(?m)^        run: (python3 scripts/module_test_runs.py .*)$", text)
        self.assertIsNotNone(command, "find the actual shipped report command")
        root = self.fixture({})
        (root / "scripts").mkdir()
        (root / "scripts/module_test_runs.py").write_text(SCRIPT.read_text(encoding="utf-8"))
        summary = root / "summary.md"
        environment = os.environ | {"GITHUB_STEP_SUMMARY": str(summary)}
        result = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", command.group(1)],
                                cwd=root, env=environment, capture_output=True, text=True)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(result.stdout, summary.read_text())
        self.assertIn("| a | 0 |", result.stdout, "the report survives enforcement failure")

        # Use the actual CI command's result as Required guards' needs context.
        # No network is needed: the Commit Hygiene receipt is an isolated fixture.
        runs = root / "runs.json"
        runs.write_text(json.dumps({"workflow_runs": [{
            "path": ".github/workflows/commit-hygiene.yml", "event": "pull_request_target",
            "head_sha": "fixture", "head_branch": "fixture", "run_number": 1, "id": 1,
            "status": "completed", "conclusion": "success",
        }]}))

        def judge(report):
            needs = {"review-guard": {"result": "success"}, "scan-config": {"result": "success"},
                     "module-test-runs": {"result": "success" if report.returncode == 0 else "failure"}}
            return subprocess.run([sys.executable, SCRIPT.with_name("required_guards.py"), "judge",
                                   "--runs", str(runs), "--event", "pull_request_target", "--sha", "fixture",
                                   "--needs", json.dumps(needs), "--workflow", str(WORKFLOW)],
                                  capture_output=True, text=True)

        rejected = judge(result)
        self.assertEqual(rejected.returncode, 1, rejected.stdout + rejected.stderr)
        self.assertIn("FAIL module-test-runs: failure", rejected.stdout)
        for module in ("a", "b"):
            (root / f"modules/{module}/tests").mkdir()
            (root / f"modules/{module}/tests/own.tftest.hcl").write_text('run "own" {}')
        passed = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", command.group(1)],
                                cwd=root, env=environment, capture_output=True, text=True)
        self.assertEqual(passed.returncode, 0, passed.stderr)
        accepted = judge(passed)
        self.assertEqual(accepted.returncode, 0, accepted.stdout + accepted.stderr)
        (root / "modules/a/tests/broken.tftest.hcl").write_text("invalid HCL")
        failed = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", command.group(1)],
                                cwd=root, env=environment, capture_output=True, text=True)
        self.assertNotEqual(failed.returncode, 0, "tee must not hide a parser failure")


if __name__ == "__main__":
    unittest.main()
