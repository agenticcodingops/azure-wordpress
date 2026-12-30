"""Exercise the contributor and CI commands on a small Terraform module."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "module_contract.py"
VARIABLE = '''variable "size" {
  type      = number
  default   = 2
  sensitive = false
}
'''
OUTPUT = '''output "size" {
  value     = var.size
  sensitive = false
}
'''


class ModuleContractTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for tree in ("base", "modules"):
            module = self.root / tree / "sample"
            module.mkdir(parents=True)
            (module / "main.tf").write_text(VARIABLE + OUTPUT)
        self.source = self.root / "modules/sample/main.tf"

    def run_check(self, *args, expected=0, title="", commits=""):
        result = subprocess.run(
            [sys.executable, SCRIPT, *args], cwd=self.root, text=True,
            input=commits, capture_output=True, env={**os.environ, "PR_TITLE": title},
        )
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
        return result.stdout

    def test_breaks(self):
        for source, message in [
            (OUTPUT, "Removed sample.inputs.size"),
            (VARIABLE, "Removed sample.outputs.size"),
            (VARIABLE.replace("= 2", "= 3") + OUTPUT, "Changed sample.inputs.size.default"),
            (VARIABLE.replace("number", "any") + OUTPUT, "Changed sample.inputs.size.type"),
            (VARIABLE.replace("false", "true") + OUTPUT, "Changed sample.inputs.size.sensitive"),
            (VARIABLE + OUTPUT.replace("false", "true"), "Changed sample.outputs.size.sensitive"),
        ]:
            with self.subTest(message=message):
                self.source.write_text(source)
                self.run_check("--write")
                self.assertIn(message, self.run_check("--base-modules", "base", expected=1,
                                                      title="test: ordinary punctuation!"))
                self.run_check("--base-modules", "base", title="feat(sample)!: change contract")
        self.run_check("--base-modules", "base", commits="test: cover output\nfeat!: change output\n")

    def test_optional_addition(self):
        self.run_check("--write")
        self.source.write_text(VARIABLE + OUTPUT + 'variable "label" { default = null }\n')
        self.assertIn("Stale", self.run_check("--base-modules", "base", expected=1,
                                              title="feat!: add label"))
        self.run_check("--write")
        self.run_check("--base-modules", "base")


if __name__ == "__main__":
    unittest.main()
