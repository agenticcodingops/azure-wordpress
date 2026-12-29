#!/usr/bin/env python3
"""Select the staged files that languages.<name>.semgrep_hook_exclude keeps from Semgrep.

Usage: semgrep_exclude.py <language> <scan-config.yaml> <NUL-delimited path list>
Prints the zero-based position of each excluded path, one per line. Positions, not
names, so that no console encoding can change which file a shell leaves out.

Semgrep does not apply .semgrepignore to explicit targets, and the hooks do not either:
that file is already present in repositories where it never affected these hooks, so
reading it now would silently stop scanning files.
"""
from pathlib import Path
import re
import runpy
import sys

# Run the sibling from its source, for the reasons given in working_dir.py.
_reader = runpy.run_path(str(Path(__file__).resolve().with_name('scan_config.py')))
EXCLUDE_KEY, load_scan_config = _reader['EXCLUDE_KEY'], _reader['load_scan_config']


def compile_pattern(pattern):
    """Turn a validated pattern into a test for a path: `*` stays inside one name, `**` spans directories.

    The path is read one name at a time while all positions in the pattern that fit so far are kept, so the
    time grows with the number of names times the number of parts. One regular expression for the whole
    pattern would try every way to share the names out between several `**`.
    """
    parts = [None if part == '**' else re.compile('[^/]*'.join(map(re.escape, part.split('*'))), re.DOTALL)
             for part in pattern.split('/')]
    end = len(parts)

    def matches(path):
        positions = {0}
        for name in path.split('/'):
            for index in range(end - 1):  # `**` before another part may stand for no directory at all
                if index in positions and parts[index] is None:
                    positions.add(index + 1)
            following = set()
            for index in positions - {end}:
                if parts[index] is None:
                    following |= {index, end} if index == end - 1 else {index}
                elif parts[index].fullmatch(name):
                    following.add(index + 1)
            positions = following
        return end in positions
    return matches


def excluded(config, language, names):
    # Without the key, a config problem unrelated to this list must not affect the scan.
    if EXCLUDE_KEY.encode() not in Path(config).read_bytes():
        return []
    settings = load_scan_config(config).get('languages', {}).get(language, {})
    patterns = [compile_pattern(pattern) for pattern in settings.get(EXCLUDE_KEY, [])]
    return [index for index, name in enumerate(names) if any(matches(name) for matches in patterns)]


if __name__ == '__main__':
    try:
        language, config, listing = sys.argv[1:]
        paths = [name.decode('utf-8', 'surrogateescape')
                 for name in Path(listing).read_bytes().split(b'\0') if name]
        for position in excluded(config, language, paths):
            print(position)
    except (OSError, ValueError, ImportError) as exc:
        print('[scan-config] ERROR: ' + ' '.join(str(exc).splitlines()), file=sys.stderr)
        raise SystemExit(1)
