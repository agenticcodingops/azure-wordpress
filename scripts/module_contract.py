"""Record and check the declared Terraform module interfaces."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import hcl2


SNAPSHOT = Path("modules/contract.json")
BREAKING = re.compile(r"^[a-z][a-z0-9-]*(?:\([^()\n]+\))?!: \S")
# Keep quoted and heredoc defaults intact when removing comments and type layout.
TYPE_TOKEN = re.compile(
    r'<<-?(?P<marker>[\w-]+)[ \t]*\r?\n.*?^[ \t]*(?P=marker)[ \t]*(?=\r?$)'
    r'|/\*.*?\*/|(?:\#|//)[^\n]*|[\w-]+|[^\s]',
    re.S | re.M,
)


def quoted_end(value, start):
    """Keep an entire quoted template, including strings in its expressions."""
    position = start + 1
    template_depth = 0
    while position < len(value):
        if template_depth:
            if value[position] == '"':
                position = quoted_end(value, position)
                continue
            match = TYPE_TOKEN.match(value, position)
            if match:
                token = match.group(0)
                template_depth += (token == "{") - (token == "}")
                position = match.end()
            else:
                position += 1
        elif value[position] == "\\":
            position += 2
        elif value[position] == '"':
            return position + 1
        elif value.startswith(("$${", "%%{"), position):
            position += 3
        elif value.startswith(("${", "%{"), position):
            template_depth = 1
            position += 2
        else:
            position += 1
    raise ValueError("Unclosed quoted type default")


def normalise_type(value):
    tokens = []
    position = 0
    while position < len(value):
        if value[position] == '"':
            end = quoted_end(value, position)
            tokens.append(value[position:end])
            position = end
            continue
        match = TYPE_TOKEN.match(value, position)
        if match:
            token = match.group(0)
            if not token.startswith(("#", "//", "/*")):
                tokens.append(token)
            position = match.end()
        else:
            position += 1
    return " ".join(tokens)


def declarations(module):
    fields = {"variable": {}, "output": {}}
    for path in sorted(module.glob("*.tf*")):
        if path.name.endswith(".tf.json"):
            document = json.loads(path.read_text())
            blocks = {}
            for kind in fields:
                declared_blocks = document.get(kind, {})
                if not isinstance(declared_blocks, list):
                    declared_blocks = [declared_blocks]
                blocks[kind] = []
                for block in declared_blocks:
                    for name, bodies in block.items():
                        if not isinstance(bodies, list):
                            bodies = [bodies]
                        for body in bodies:
                            blocks[kind].append({name: body})
        elif path.suffix == ".tf":
            with path.open() as stream:
                blocks = hcl2.load(stream)
        else:
            continue
        for kind, entries in fields.items():
            for block in blocks.get(kind, []):
                entries.update(block)
    return fields


def generate(directory):
    modules = {}
    for module in sorted(directory.iterdir()):
        if not module.is_dir() or module.name.startswith("."):
            continue
        data = json.loads(subprocess.check_output([
            "terraform-docs", "json", "--show", "inputs", "--show", "outputs", module,
        ]))
        declared = declarations(module)
        inputs = {}
        for item in data["inputs"] or []:
            name = item["name"]
            inputs[name] = {
                "type": normalise_type(item["type"]),
                "required": item["required"],
                "default": item["default"],
                "sensitive": declared["variable"][name].get("sensitive", False),
            }
        outputs = {}
        for item in data["outputs"] or []:
            name = item["name"]
            output = declared["output"][name]
            outputs[name] = {"sensitive": output.get("sensitive", False)}
            if "type" in output:
                outputs[name]["type"] = output["type"]
        modules[module.name] = {"inputs": inputs, "outputs": outputs}
    return modules


def breaking_changes(base, current):
    for module, interface in base.items():
        if module not in current:
            yield f"Removed module {module}"
            continue
        for name, fields in current[module]["inputs"].items():
            if name not in interface["inputs"] and fields["required"]:
                yield f"Added required input {module}.inputs.{name}"
        for kind, entries in interface.items():
            for name, fields in entries.items():
                after = current[module][kind].get(name)
                if after is None:
                    yield f"Removed {module}.{kind}.{name}"
                else:
                    for key in sorted(fields.keys() | after.keys()):
                        if key not in fields or key not in after or json.dumps(
                            fields[key], sort_keys=True
                        ) != json.dumps(after[key], sort_keys=True):
                            yield f"Changed {module}.{kind}.{name}.{key}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write", action="store_true")
    mode.add_argument("--base-modules", type=Path)
    args = parser.parse_args()
    current = generate(SNAPSHOT.parent)
    rendered = json.dumps(current, sort_keys=True, indent=2) + "\n"
    if args.write:
        SNAPSHOT.write_text(rendered)
        return 0
    if not SNAPSHOT.is_file() or rendered != SNAPSHOT.read_text():
        print("Stale module contract. Run python3 scripts/module_contract.py --write.")
        return 1
    if args.base_modules:
        changes = list(breaking_changes(generate(args.base_modules), current))
        if changes:
            print("\n".join(changes))
            titles = [os.environ.get("PR_TITLE", ""), *sys.stdin.read().splitlines()]
            if not any(BREAKING.match(title) for title in titles):
                print("Mark the breaking change with ! in the PR title or a commit subject.")
                return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
