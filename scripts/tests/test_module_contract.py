"""Exercise the contributor and CI commands on a small Terraform module."""

from decimal import Decimal
import errno
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "module_contract.py"
WORKFLOW = SCRIPT.parents[1] / ".github/workflows/module-contract.yml"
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
        return result.stdout + result.stderr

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

    def test_declared_type_is_not_inferred_from_default(self):
        source = 'variable "size" {\n  default = 2\n}\n'
        (self.root / "base/sample/main.tf").write_text(source)
        self.source.write_text(source.replace("  default", "  type = any\n  default"))
        self.run_check("--write")
        self.run_check("--base-modules", "base")
        self.source.write_text(source.replace("  default", "  type = number\n  default"))
        self.run_check("--write")
        self.assertIn("Changed sample.inputs.size.type", self.run_check(
            "--base-modules", "base", expected=1,
        ))
        self.run_check("--base-modules", "base", title="feat!: constrain size")

    def test_overrides_preserve_and_replace_effective_attributes(self):
        self.source = self.source.rename(self.source.with_name("zzzz.tf"))
        for filename in ("override.tf", "first_override.tf", "override.tf.json", "first_override.tf.json"):
            with self.subTest(filename=filename):
                override = self.source.with_name(filename)
                if filename.endswith(".json"):
                    contents = json.dumps({"variable": {"size": {"sensitive": True}},
                                           "output": {"size": {"sensitive": True}}})
                else:
                    contents = 'variable "size" { sensitive = true }\noutput "size" { sensitive = true }\n'
                override.write_text(contents)
                try:
                    self.run_check("--write")
                    snapshot = json.loads((self.root / "modules/contract.json").read_text())
                    self.assertEqual(snapshot["sample"]["inputs"]["size"], {
                        "type": "number", "required": False, "default": 2, "sensitive": True,
                    })
                    changes = self.run_check("--base-modules", "base", expected=1)
                    self.assertIn("Changed sample.inputs.size.sensitive", changes)
                    self.assertIn("Changed sample.outputs.size.sensitive", changes)
                    self.run_check("--base-modules", "base", title="feat!: protect values")
                finally:
                    override.unlink()

    def test_documentation_ignores_cannot_hide_contract_entries(self):
        source = "# terraform-docs-ignore\n" + VARIABLE + "# terraform-docs-ignore\n" + OUTPUT
        (self.root / "base/sample/main.tf").write_text(source)
        self.source.write_text(source)
        self.run_check("--write")
        snapshot = json.loads((self.root / "modules/contract.json").read_text())
        self.assertIn("size", snapshot["sample"]["inputs"])
        self.assertIn("size", snapshot["sample"]["outputs"])
        self.source.write_text(source.replace("= 2", "= 3").replace("sensitive = false", "sensitive = true"))
        self.run_check("--write")
        changes = self.run_check("--base-modules", "base", expected=1)
        self.assertIn("Changed sample.inputs.size.default", changes)
        self.assertIn("Changed sample.outputs.size.sensitive", changes)
        self.run_check("--base-modules", "base", title="feat!: change ignored declarations")

    def test_numeric_defaults_keep_precision_and_canonical_equivalence(self):
        cases = (
            ("2", "2.0", False),
            ("1e-400", "1E-400", False),
            ("0", "-0", False),
            ("0.0", "-0e100", False),
            ('{"a":[0,{"n":0.0}]}', '{"a":[-0.0,{"n":-0e100}]}', False),
            ('"-0"', '"0"', True),
            ("false", "0", True),
            ("true", "1", True),
            ("9007199254740992", "9007199254740993", True),
            ("9007199254740992.0", "9007199254740993.0", True),
            ("0.123456789012345678901234567890", "0.123456789012345678901234567891", True),
            ("1e-400", "2e-400", True),
            ("1e400", "2e400", True),
            ('{"a":[9007199254740992,{"n":1e-400}]}',
             '{"a":[9007199254740993,{"n":2e-400}]}', True),
        )
        self.source.unlink()
        (self.root / "base/sample/main.tf").unlink()
        for syntax in ("tf", "tf.json"):
            base_source = self.root / f"base/sample/main.{syntax}"
            head_source = self.root / f"modules/sample/main.{syntax}"

            def declaration(token):
                if syntax == "tf":
                    return 'variable "size" {\n  default = ' + token + '\n}\n'
                return '{"variable":{"size":{"default":' + token + '}}}\n'

            for before, after, breaking in cases:
                with self.subTest(syntax=syntax, before=before, after=after):
                    base_source.write_text(declaration(before))
                    head_source.write_text(declaration(after))
                    self.run_check("--write")
                    snapshot = json.loads((self.root / "modules/contract.json").read_text(),
                                          parse_float=Decimal, parse_int=Decimal)
                    default = snapshot["sample"]["inputs"]["size"]["default"]
                    expected_type = (dict if after.startswith("{") else
                                     str if after.startswith('"') else Decimal)
                    self.assertIsInstance(default, expected_type)
                    changes = self.run_check("--base-modules", "base", expected=int(breaking))
                    if breaking:
                        self.assertIn("Changed sample.inputs.size.default", changes)
                        self.run_check("--base-modules", "base", title="feat!: change exact default")
            base_source.unlink()
            head_source.unlink()

    def test_constant_defaults_are_evaluated_as_json_values(self):
        source = 'variable "size" {\n  default = 3\n}\n'
        (self.root / "base/sample/main.tf").write_text(source)
        for syntax, contents, expected in (
            ("tf", source.replace("= 3", "= 1 + 2"), 3),
            ("tf.json", '{"variable":{"size":{"default":3}}}\n', 3),
            ("tf.json", '{"variable":{"size":{"default":"${1 + 2}"}}}\n', "${1 + 2}"),
        ):
            with self.subTest(syntax=syntax, expected=expected):
                base = source if expected == 3 else source.replace("= 3", '= "$${1 + 2}"')
                (self.root / "base/sample/main.tf").write_text(base)
                self.source.unlink()
                self.source = self.source.with_name(f"main.{syntax}")
                self.source.write_text(contents)
                self.run_check("--write")
                snapshot = json.loads((self.root / "modules/contract.json").read_text())
                self.assertEqual(snapshot["sample"]["inputs"]["size"]["default"], expected)
                self.run_check("--base-modules", "base")

    def test_merge_commit_marker_uses_workflow_history_command(self):
        line = next(line.strip() for line in WORKFLOW.read_text().splitlines()
                    if line.strip().startswith("git log "))
        history_command = shlex.split(line.partition(" > ")[0])
        self.source.write_text(VARIABLE.replace("= 2", "= 3") + OUTPUT)
        self.run_check("--write")
        for marker in (True, False):
            with self.subTest(marker=marker):
                history = self.root / ("marked-history" if marker else "ordinary-history")
                history.mkdir()

                def git(*args):
                    return subprocess.check_output(["git", *args], cwd=history, text=True,
                                                   stderr=subprocess.STDOUT).strip()

                git("init", "--initial-branch=main")
                git("config", "user.name", "Module Contract Test")
                git("config", "user.email", "contract-test@example.invalid")
                git("config", "commit.gpgsign", "false")
                (history / "base").write_text("base\n")
                git("add", "base")
                git("commit", "-m", "test: base")
                base = git("rev-parse", "HEAD")
                git("switch", "-c", "topic")
                (history / "topic").write_text("topic\n")
                git("add", "topic")
                git("commit", "-m", "test: topic")
                git("switch", "main")
                (history / "main").write_text("main\n")
                git("add", "main")
                git("commit", "-m", "test: main")
                subject = "feat!: acknowledge interface change" if marker else "Merge branch 'topic'"
                git("merge", "--no-ff", "topic", "-m", subject)
                head = git("rev-parse", "HEAD")
                command = [arg.replace("$BASE_SHA", base).replace("$HEAD_SHA", head)
                           for arg in history_command]
                subjects = subprocess.check_output(command, cwd=history, text=True)
                self.run_check("--base-modules", "base", commits=subjects, expected=0 if marker else 1)

    def test_invalid_declarations_do_not_replace_snapshot(self):
        self.run_check("--write")
        snapshot = (self.root / "modules/contract.json").read_text()
        for filename, contents, message in (
            ("extra.tf", VARIABLE, "duplicate variable"),
            ("extra.tf.json", '{"variable":[{"size":{"default":3}}]}', "duplicate variable"),
            ("extra.tf", OUTPUT, "duplicate output"),
            ("override.tf", 'variable "absent" { default = 2 }', "missing base declaration"),
            ("override.tf", 'output "absent" { value = 2 }', "missing base declaration"),
        ):
            with self.subTest(filename=filename, message=message):
                extra = self.source.with_name(filename)
                extra.write_text(contents)
                try:
                    self.assertIn(message, self.run_check("--write", expected=1))
                    self.assertEqual((self.root / "modules/contract.json").read_text(), snapshot)
                finally:
                    extra.unlink()

    def test_json_type_constraints_are_literal_native_type_text(self):
        self.source.unlink()
        self.source = self.source.with_name("main.tf.json")
        source = {"variable": {"size": {"type": "list(string)", "default": []}}}
        self.source.write_text(json.dumps(source))
        self.run_check("--write")
        snapshot = (self.root / "modules/contract.json").read_text()
        self.assertEqual(json.loads(snapshot)["sample"]["inputs"]["size"]["type"], "list ( string )")
        source["variable"]["size"]["type"] = "${list(string)}"
        self.source.write_text(json.dumps(source))
        self.run_check("--write", expected=1)
        self.assertEqual((self.root / "modules/contract.json").read_text(), snapshot)

    def test_hash_prefixed_source_is_public_but_editor_backup_is_not(self):
        self.source = self.source.rename(self.source.with_name("#variables.tf"))
        self.source.with_name("#scratch.tf#").write_text("not valid terraform {{{")
        self.run_check("--write")
        self.run_check("--base-modules", "base")
        snapshot = json.loads((self.root / "modules/contract.json").read_text())
        self.assertIn("size", snapshot["sample"]["inputs"])

    def test_module_directory_symlink_is_public_and_broken_link_fails(self):
        target = self.root / "linked-source"
        target.mkdir()
        (target / "main.tf").write_text(VARIABLE + OUTPUT)
        link = self.root / "modules/linked"
        try:
            link.symlink_to(target, target_is_directory=True)
        except OSError as error:
            if error.errno in (errno.EACCES, errno.EPERM, errno.ENOSYS, errno.EOPNOTSUPP):
                self.skipTest(f"Directory symlink creation unavailable: {error}")
            raise
        self.assertTrue(link.is_symlink() and link.is_dir())
        self.run_check("--write")
        self.run_check("--base-modules", "base")
        snapshot = (self.root / "modules/contract.json").read_text()
        self.assertIn("linked", json.loads(snapshot))
        link.unlink()
        link.symlink_to(self.root / "missing-module", target_is_directory=True)
        self.run_check("--write", expected=1)
        self.assertEqual((self.root / "modules/contract.json").read_text(), snapshot)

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
