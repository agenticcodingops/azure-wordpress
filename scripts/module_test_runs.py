"""Report Terraform test runs that target each local module."""

import argparse
import os
from pathlib import Path

import hcl2


def blocks(path, kind):
    with path.open(encoding="utf-8") as source:
        for block in hcl2.load(source).get(kind, []):
            yield from block.values()


def counts(root):
    totals = {p: 0 for p in sorted((root / "modules").iterdir()) if p.is_dir()}
    wrappers = {}

    def targets(directory):
        if directory in totals:
            return {directory}
        if directory not in wrappers:
            wrappers[directory] = {
                (directory / source).resolve()
                for path in directory.glob("*.tf")
                for call in blocks(path, "module")
                if (source := call.get("source", "")).startswith(("./", "../"))
            } & totals.keys()
        return wrappers[directory]

    for folder, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in {".terraform", ".git", "node_modules", ".claude"}]
        suite = Path(folder)
        config = suite.parent if suite.name in {"tests", "test-suites"} else suite
        for name in files:
            if not name.endswith(".tftest.hcl"):
                continue
            for run in blocks(suite / name, "run"):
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
