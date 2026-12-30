"""Report Terraform test runs that target each local module.

Use the consumer's Terraform 1.9.8 test-filename discovery rules.
"""

import argparse
import json
import os
from pathlib import Path

import hcl2


def named_blocks(path, kind):
    with path.open(encoding="utf-8") as source:
        data = json.load(source) if path.name.endswith(".tf.json") else hcl2.load(source)
    groups = data.get(kind, [])
    for group in groups if isinstance(groups, list) else [groups]:
        for name, bodies in group.items():
            for body in bodies if isinstance(bodies, list) else [bodies]:
                yield name, body


def configuration_files(directory):
    return sorted(path for path in directory.iterdir()
                  if path.is_file() and not path.name.startswith(".")
                  and path.name.endswith((".tf", ".tf.json")))


def module_sources(directory):
    """Merge module source attributes in Terraform's normal-then-override order."""
    declarations = {}
    files = configuration_files(directory)
    for overrides in (False, True):
        for path in files:
            override = (path.name in {"override.tf", "override.tf.json"}
                        or path.name.endswith(("_override.tf", "_override.tf.json")))
            if override != overrides:
                continue
            for name, attributes in named_blocks(path, "module"):
                if (name in declarations) != override:
                    raise ValueError(f"{path}: duplicate module or override without a base: {name}")
                declarations.setdefault(name, {}).update(attributes)
    for name, attributes in declarations.items():
        source = attributes.get("source")
        if not isinstance(source, str):
            raise ValueError(f"{directory}: module {name} needs a literal source")
        yield source


def counts(root):
    root = root.resolve()
    totals = {p: 0 for p in sorted((root / "modules").iterdir())
              if p.is_dir() and not p.name.startswith(".")}
    wrappers = {}

    def targets(directory, visiting=frozenset()):
        if directory in totals:
            return {directory}
        if directory in visiting:
            raise ValueError(f"{directory}: cyclic local module sources")
        if not directory.is_dir():
            raise ValueError(f"{directory}: local module directory does not exist")
        if directory not in wrappers:
            modules = set()
            for source in module_sources(directory):
                if source.startswith(("./", "../")):
                    modules.update(targets((directory / source).resolve(), visiting | {directory}))
            wrappers[directory] = modules
        return wrappers[directory]

    def configuration_root(suite):
        # A conventional test-directory keeps the enclosing root even when a
        # nested helper contains .tf files. Public modules named tests remain
        # modules, rather than being mistaken for a conventional test directory.
        ancestors = []
        for directory in (suite, *suite.parents):
            ancestors.append(directory)
            if (directory != root and directory not in totals
                    and directory.name in {"tests", "test-suites"}):
                parent = directory.parent
                if parent in totals or configuration_files(parent):
                    return parent
            if directory == root:
                break
        # For another nested -test-directory, retain nearest-config fallback.
        for directory in ancestors:
            if directory in totals or configuration_files(directory):
                return directory
        return suite

    for folder, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in {".terraform", ".git", "node_modules", ".claude"}]
        suite = Path(folder)
        for name in files:
            # Terraform 1.9.8 ignores dot-prefixed tests; 1.17.2 also loads
            # them. Do not credit tests the consumer's suite will not execute.
            if name.startswith(".") or not name.endswith(".tftest.hcl"):
                continue
            config = configuration_root(suite)
            for _, run in named_blocks(suite / name, "run"):
                target = config
                if "module" in run:
                    source = run["module"][0]["source"]
                    if not source.startswith(("./", "../")):
                        continue
                    target = (config / source).resolve()
                for module in targets(target):
                    totals[module] += 1
    return totals


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-tests", action="store_true", help="fail on a zero count")
    args = parser.parse_args()
    totals = counts(Path.cwd())
    print("| Module | Run blocks |")
    print("| --- | ---: |")
    for module, total in totals.items():
        print(f"| {module.name} | {total} |")
    return int(args.require_tests and 0 in totals.values())


if __name__ == "__main__":
    raise SystemExit(main())
