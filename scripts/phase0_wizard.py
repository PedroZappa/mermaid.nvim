#!/usr/bin/env python3
"""Opt-in interactive wizard for Phase 0 manual verification.

The wizard never runs as part of ``make check`` or CI. It launches Neovim with
the prototype init file, prints each case before and after launch, collects a
verdict, and appends a machine-readable JSON line to the results log.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Sequence

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "prototypes" / "phase0"))

from catalog import (  # noqa: E402
    CASES,
    Case,
    append_result,
    make_result,
    parse_verdict,
    select_cases,
)

INIT_FILE = ROOT / "prototypes" / "phase0" / "minimal_init.lua"
DEFAULT_RESULTS = ROOT / "docs" / "phase0-results.jsonl"
FIXTURE_DIR = Path(tempfile.gettempdir()) / "mermaid-phase0-wizard"

FORCE_COLOR = bool(os.environ.get("FORCE_COLOR") or os.environ.get("CLICOLOR_FORCE"))
NO_COLOR = bool(os.environ.get("NO_COLOR"))
USE_COLOR = FORCE_COLOR or (sys.stdout.isatty() and not NO_COLOR)


def paint(text: str, code: str) -> str:
    """Wrap text in an ANSI color code when color output is enabled.

    Color is enabled on a TTY unless NO_COLOR is set, or when FORCE_COLOR is
    set. This keeps logs and automated gates plain.

    Args:
        text: Text to style.
        code: SGR parameter code, such as ``32`` for green.

    Returns:
        Styled text, or the original text when color is disabled.
    """
    if not USE_COLOR:
        return text
    return f"\033[{code}m{text}\033[0m"


def title(text: str) -> str:
    """Style a case title in bold magenta.

    Args:
        text: Case title.

    Returns:
        Styled title.
    """
    return paint(text, "1;35")


def tier_label(text: str) -> str:
    """Style a tier label in cyan.

    Args:
        text: Tier and complexity text.

    Returns:
        Styled label.
    """
    return paint(text, "36")


def expected_label(text: str) -> str:
    """Style an expected-check line in blue.

    Args:
        text: Expected check.

    Returns:
        Styled text.
    """
    return paint(text, "34")


def success(text: str) -> str:
    """Style success output in green.

    Args:
        text: Success message.

    Returns:
        Styled text.
    """
    return paint(text, "32")


def warning(text: str) -> str:
    """Style warning output in yellow.

    Args:
        text: Warning message.

    Returns:
        Styled text.
    """
    return paint(text, "33")


def failure(text: str) -> str:
    """Style failure output in red.

    Args:
        text: Failure message.

    Returns:
        Styled text.
    """
    return paint(text, "31")


def print_case(case: Case) -> None:
    """Print a case with colored headers while keeping catalog rendering pure.

    Args:
        case: Case to display.
    """
    lines = case.render().splitlines()
    print(title(lines[0]))
    print(tier_label(lines[1]))
    for line in lines[2:]:
        print(expected_label(line) if line.startswith("Expected:") else line)


def build_parser() -> argparse.ArgumentParser:
    """Build the command-line parser.

    Returns:
        Parser exposing the standard wizard flags.
    """
    parser = argparse.ArgumentParser(
        description="Opt-in Phase 0 manual verification wizard.",
    )
    parser.add_argument("--run", action="store_true", help="run the wizard interactively")
    parser.add_argument("--list", action="store_true", help="list cases and exit")
    parser.add_argument("--only", default="", help="comma-separated case ids")
    parser.add_argument(
        "--tier",
        choices=("baseline", "layout", "stress"),
        help="restrict to one tier",
    )
    parser.add_argument(
        "--resume",
        action="store_true",
        help="skip cases already passed in the results file",
    )
    parser.add_argument(
        "--no-launch",
        action="store_true",
        help="do not launch Neovim; the operator already has it open",
    )
    parser.add_argument(
        "--results",
        type=Path,
        default=DEFAULT_RESULTS,
        help=f"results JSONL path (default: {DEFAULT_RESULTS})",
    )
    return parser


def print_catalog() -> None:
    """Print every case in escalating tier order."""
    for case in CASES:
        print_case(case)
        print()


def launch_neovim(fixture: Path) -> int:
    """Launch Neovim with the prototype init file and per-case steps.

    The fixture path is passed through ``MERMAID_PHASE0_CASE_FILE`` so
    ``minimal_init.lua`` appends the numbered steps, expected check and
    repeatable commands below the demo Markdown content.

    Args:
        fixture: Per-case fixture file produced by ``Case.write_fixture``.

    Returns:
        Process exit status.

    Raises:
        FileNotFoundError: when nvim is not installed.
    """
    env = os.environ.copy()
    env["MERMAID_PHASE0_CASE_FILE"] = str(fixture)
    return subprocess.run(["nvim", "-u", str(INIT_FILE)], cwd=ROOT, env=env, check=False).returncode


def prompt_verdict(case: Case) -> tuple[str, str | None]:
    """Prompt until a valid verdict is entered.

    Args:
        case: Case being reported.

    Returns:
        Canonical verdict and optional note. ``relaunch`` and ``quit`` carry
        no note and are handled by the caller.
    """
    while True:
        try:
            prompt = f"Verdict for {case.case_id} [p]ass/[f]ail/[s]kip/[n]ote/[r]elaunch/[q]uit: "
            raw = input(title(prompt))
        except EOFError:
            return "quit", None
        verdict = parse_verdict(raw)
        if verdict is None:
            print("Unrecognised verdict. Use p, f, s, n, r or q.")
            continue
        if verdict in ("relaunch", "quit"):
            return verdict, None
        if verdict == "pass":
            return verdict, None
        prompt = "Reason (short): " if verdict == "fail" else "Note (short): "
        try:
            note = input(prompt).strip() or None
        except EOFError:
            note = None
        return verdict, note


def passed_complexities(path: Path) -> set[int]:
    """Read complexities of cases already recorded as passed.

    Args:
        path: Results JSONL file.

    Returns:
        Set of complexity values for passed cases.
    """
    by_id = {case.case_id: case for case in CASES}
    values: set[int] = set()
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        record = json.loads(line)
        if record.get("status") != "pass":
            continue
        case_id = record.get("case_id")
        case = by_id.get(case_id) if isinstance(case_id, str) else None
        if case:
            values.add(case.complexity)
    return values


def confirm_escalation(selected: Sequence[Case], results: Path) -> bool:
    """Warn when a later tier is run before earlier tiers passed.

    Args:
        selected: Cases about to be run.
        results: Results JSONL file.

    Returns:
        True when the operator confirms, False otherwise.
    """
    if not selected:
        return False
    passed = passed_complexities(results)
    first = selected[0]
    if first.complexity == 1 or first.complexity - 1 in passed:
        return True
    print(warning(
        f"WARNING: {first.case_id} is complexity {first.complexity} but no prior "
        "case at the previous complexity has passed. Earlier failures make later "
        "results hard to interpret."
    ))
    try:
        answer = input("Continue anyway? [y/N]: ").strip().lower()
    except EOFError:
        return False
    return answer in ("y", "yes")


def run_wizard(args: argparse.Namespace) -> int:
    """Run the interactive case loop.

    Args:
        args: Parsed command-line arguments.

    Returns:
        Process exit status.
    """
    only = [item for item in args.only.split(",") if item.strip()]
    selected = select_cases(only=only, tier=args.tier, resume_path=args.results if args.resume else None)
    if not selected:
        print("No cases selected.")
        return 0
    if not confirm_escalation(selected, args.results):
        print("Aborted.")
        return 1

    for case in selected:
        while True:
            print()
            print_case(case)
            fixture = case.write_fixture(FIXTURE_DIR)
            print(f"Fixture: {tier_label(str(fixture))}")
            if not args.no_launch:
                try:
                    input("Press Enter to launch Neovim...")
                except EOFError:
                    return 130
                status = launch_neovim(fixture)
                print(f"Neovim exited with status {status}.")
            print()
            print_case(case)

            verdict, note = prompt_verdict(case)
            if verdict == "relaunch":
                continue
            if verdict == "quit":
                print("Quitting; prior verdicts are preserved.")
                return 0

            append_result(args.results, make_result(case, verdict, note))
            print(success(f"Recorded {case.case_id}: {verdict}"))
            if verdict == "fail":
                print(failure("Stopping after a failure; resolve it before running later tiers."))
                return 1
            break

    print(f"Results: {tier_label(str(args.results))}")
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entry point.

    Args:
        argv: Optional argument sequence; defaults to sys.argv.

    Returns:
        Process exit status.
    """
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.list:
        print_catalog()
        return 0
    if not args.run:
        parser.print_help()
        return 0
    try:
        return run_wizard(args)
    except KeyboardInterrupt:
        print("\nInterrupted; prior verdicts are preserved.")
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
