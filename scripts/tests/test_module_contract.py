"""Exercise the contributor and CI commands on a small Terraform module."""

import json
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

    def test_required_input_addition_breaks_only_existing_callers(self):
        required = 'variable "region" { type = string }\n'
        self.source.write_text(VARIABLE + OUTPUT + required)
        self.assertIn("Stale", self.run_check(
            "--base-modules", "base", expected=1, title="feat!: add required input",
            commits="feat!: add required input\n",
        ))
        self.run_check("--write")
        self.assertIn("Added required input sample.inputs.region", self.run_check(
            "--base-modules", "base", expected=1, title="feat: add required input",
        ))
        self.run_check("--base-modules", "base", title="feat(sample)!: add required input")
        self.run_check("--base-modules", "base", commits="feat!: add required input\n")

        for addition in (
            'variable "region" {\n  type = string\n  default = "global"\n}\n',
            'output "label" { value = "sample" }\n',
        ):
            with self.subTest(addition=addition):
                self.source.write_text(VARIABLE + OUTPUT + addition)
                self.run_check("--write")
                self.run_check("--base-modules", "base")

        self.source.write_text(VARIABLE + OUTPUT)
        new_module = self.root / "modules/new_module"
        new_module.mkdir()
        (new_module / "main.tf").write_text(required)
        self.run_check("--write")
        self.run_check("--base-modules", "base")

    def test_json_block_arrays_match_objects_and_enforce_sensitivity(self):
        document = {
            "variable": {
                "size": {"type": "number", "default": 2, "sensitive": False},
                "label": {"type": "string", "default": "sample", "sensitive": False},
            },
            "output": {
                "size": {"value": "${var.size}", "sensitive": False},
                "label": {"value": "${var.label}", "sensitive": False},
            },
        }
        base = self.root / "base/sample"
        (base / "main.tf").unlink()
        (base / "main.tf.json").write_text(json.dumps(document))
        self.source.unlink()
        self.source = self.source.with_suffix(".tf.json")
        self.source.write_text(json.dumps(document))
        self.run_check("--write")
        snapshot = (self.root / "modules/contract.json").read_text()

        def write_arrays(block_arrays, label_arrays, sensitive=False):
            arrays = json.loads(json.dumps(document))
            arrays["variable"]["size"]["sensitive"] = sensitive
            arrays["output"]["size"]["sensitive"] = sensitive
            if label_arrays:
                arrays = {kind: {name: [body] for name, body in entries.items()}
                          for kind, entries in arrays.items()}
            if block_arrays:
                arrays = {kind: [{name: body} for name, body in entries.items()]
                          for kind, entries in arrays.items()}
            self.source.write_text(json.dumps(arrays))

        for block_arrays, label_arrays in ((True, False), (False, True), (True, True)):
            with self.subTest(block_arrays=block_arrays, label_arrays=label_arrays):
                write_arrays(block_arrays, label_arrays)
                self.run_check("--write")
                self.assertEqual((self.root / "modules/contract.json").read_text(), snapshot)
                self.run_check("--base-modules", "base")

                write_arrays(block_arrays, label_arrays, sensitive=True)
                self.run_check("--write")
                changes = self.run_check("--base-modules", "base", expected=1)
                self.assertIn("Changed sample.inputs.size.sensitive", changes)
                self.assertIn("Changed sample.outputs.size.sensitive", changes)
                self.run_check("--base-modules", "base", title="feat!: change JSON sensitivity")

    def test_heredoc_default_preserves_content_not_outer_layout(self):
        source = '''variable "config" {
  type = object({
    label = optional(string, <<-TEXT
      two  words # // /* literal */
    TEXT
    )
  })
  default = {}
}
'''
        (self.root / "base/sample/main.tf").write_text(source)
        formatted = source.replace("object({", "object( { # layout only").replace(
            "optional(string,", "optional( string, /* layout only */"
        ).replace("  })", "  } )")
        self.source.write_text(formatted)
        self.run_check("--write")
        self.run_check("--base-modules", "base")

        self.source.write_text(formatted.replace("two  words", "two words"))
        self.run_check("--write")
        self.assertIn("Changed sample.inputs.config.type", self.run_check(
            "--base-modules", "base", expected=1
        ))
        self.run_check("--base-modules", "base", title="feat!: change heredoc default")

    def test_quoted_template_preserves_nested_string_content(self):
        source = '''variable "config" {
  type = object({
    label = optional(string, "prefix ${"two  words"} suffix")
    escaped = optional(string, "$${literal}")
  })
  default = {}
}
'''
        (self.root / "base/sample/main.tf").write_text(source)
        formatted = source.replace("object({", "object( { # layout only").replace(
            "optional(string,", "optional( string, /* layout only */"
        ).replace("  })", "  } )")
        self.source.write_text(formatted)
        self.run_check("--write")
        self.run_check("--base-modules", "base")

        self.source.write_text(formatted.replace("two  words", "two words"))
        self.run_check("--write")
        self.assertIn("Changed sample.inputs.config.type", self.run_check(
            "--base-modules", "base", expected=1
        ))
        self.run_check("--base-modules", "base", title="feat!: change quoted default")


if __name__ == "__main__":
    unittest.main()
