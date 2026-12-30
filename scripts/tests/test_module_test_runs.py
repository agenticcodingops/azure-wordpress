import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "module_test_runs.py"


class ModuleTestRuns(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
