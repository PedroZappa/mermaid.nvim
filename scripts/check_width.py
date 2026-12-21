#!/usr/bin/env python3
"""Check source line width without requiring a formatter dependency.

Usage::

    python3 scripts/check_width.py 120 file1.lua file2.py

The limit is passed as the first argument so the Makefile owns the policy.
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Sequence


def check_files(limit: int, paths: Sequence[Path]) -> int:
    """Report lines longer than the configured limit.

    Args:
        limit: Maximum allowed line length.
        paths: Files to inspect.

    Returns:
        Zero when all lines fit, one otherwise.
    """
    violations: list[str] = []
    for path in paths:
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if len(line) > limit:
                violations.append(f"{path}:{number}: {len(line)} > {limit}")
    if violations:
        print("format-check: lines exceed the width limit")
        for violation in violations:
            print(f"  {violation}")
        return 1
    print(f"format-check: {len(paths)} files within {limit} columns")
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entry point.

    Args:
        argv: Optional arguments; defaults to sys.argv.

    Returns:
        Process exit status.
    """
    args = list(sys.argv[1:] if argv is None else argv)
    if not args:
        print("usage: check_width.py <limit> <file...>", file=sys.stderr)
        return 2
    try:
        limit = int(args[0])
    except ValueError:
        print("check_width.py: limit must be an integer", file=sys.stderr)
        return 2
    if limit < 1:
        print("check_width.py: limit must be positive", file=sys.stderr)
        return 2
    return check_files(limit, [Path(item) for item in args[1:]])


if __name__ == "__main__":
    raise SystemExit(main())
