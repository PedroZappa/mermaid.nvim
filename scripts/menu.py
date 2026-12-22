#!/usr/bin/env python3
"""Interactive selector for mermaid.nvim's opt-in manual-testing wizards.

One catalog is the single source of truth for wizard ids, descriptions and
launch commands. Makefile aliases keep documented target names working by
delegating to ``--select <id>``. The menu and its entries are strictly opt-in
and never called by ``make check``, ``make verify`` or CI.

Usage: python3 scripts/menu.py --menu wizards [--list | --select <id>] [-- extra...]
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Mapping, Sequence

ROOT = Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Entry:
    """One selectable opt-in wizard command.

    Attributes:
        id: Stable Make target name and selector.
        title: Short human-readable label.
        group: Display group shown by --list and the picker.
        description: One-line description of what the wizard does.
        command: Executable name; ``nvim`` honours the ``NVIM`` override.
        args: Arguments passed to the executable.
        env: Environment overrides for the launch.
    """

    id: str
    title: str
    group: str
    description: str
    command: str
    args: tuple[str, ...]
    env: Mapping[str, str] = field(default_factory=dict)


CATALOG: tuple[Entry, ...] = (
    Entry(
        id="wizard",
        title="Phase 0 native wizard",
        group="phase0",
        description="16 escalating vim.ui.img cases in direct Ghostty",
        command="python3",
        args=("scripts/phase0_wizard.py", "--run"),
    ),
    Entry(
        id="tmux-wizard",
        title="Phase 0 tmux passthrough wizard",
        group="phase0",
        description="11 escalating tmux DCS passthrough assessment cases",
        command="python3",
        args=("scripts/tmux_wizard.py", "--run"),
    ),
)

HELP = """Usage: python3 scripts/menu.py --menu wizards [options] [-- extra...]

Choose an opt-in wizard from the catalog, or launch one directly. Never called
by make check, make verify, or CI.

  --menu <name>       catalog name (wizards)
  --list              list numbered entries grouped by category
  --select <id>       launch one entry without prompting
  -- extra...         extra arguments forwarded to the selected wizard
  -h, --help          show this help

With no --list or --select, an interactive numbered picker is shown.
"""


def render_menu(entries: Sequence[Entry]) -> str:
    """Render the numbered catalog grouped by category.

    Args:
        entries: Ordered catalog entries.

    Returns:
        Multiline menu text.
    """
    lines = ["mermaid.nvim — opt-in wizards", ""]
    group: str | None = None
    for index, entry in enumerate(entries, 1):
        if entry.group != group:
            group = entry.group
            if lines[-1] != "":
                lines.append("")
            lines.append(f"== {group} ==")
            lines.append("")
        lines.append(f"  {index:2d}) {entry.id:<14} {entry.title} — {entry.description}")
    lines.extend(["", "Enter a number or id; q quits."])
    return "\n".join(lines)


def resolve_entry(entries: Sequence[Entry], choice: str) -> Entry | None:
    """Resolve a picker answer to one catalog entry.

    Accepts a 1-based index, an exact id, or a unique case-insensitive id
    substring. Ambiguous, out-of-range and unknown answers resolve to None.

    Args:
        entries: Catalog to search.
        choice: Number or id typed by the operator.

    Returns:
        Matching entry, or None when unresolved.
    """
    query = choice.strip()
    if not query:
        return None
    if query.isdigit():
        index = int(query) - 1
        return entries[index] if 0 <= index < len(entries) else None
    exact = next((entry for entry in entries if entry.id == query), None)
    if exact:
        return exact
    lower = query.lower()
    matches = [entry for entry in entries if lower in entry.id.lower()]
    return matches[0] if len(matches) == 1 else None


def build_invocation(entry: Entry, extra: Sequence[str] = ()) -> tuple[str, list[str], dict[str, str]]:
    """Compose the command, arguments and environment used to launch an entry.

    Args:
        entry: Catalog entry to launch.
        extra: Extra arguments forwarded verbatim.

    Returns:
        Tuple of executable, full argument list and inherited environment with
        the entry's overrides applied. ``python3`` honours the ``PYTHON`` var.
    """
    command = entry.command
    if command == "python3":
        command = os.environ.get("PYTHON", "python3")
    elif command == "nvim":
        command = os.environ.get("NVIM", "nvim")
    env = os.environ.copy()
    env.update(entry.env)
    return command, [*entry.args, *extra], env


def parse_args(argv: Sequence[str]) -> tuple[str | None, bool, bool, str | None, list[str]]:
    """Parse menu CLI options; arguments after ``--`` are forwarded.

    Args:
        argv: Arguments excluding the Python executable and script.

    Returns:
        Tuple of ``(menu, list_only, help_only, select_id, extra)``.

    Raises:
        ValueError: On an unknown option or missing flag value.
    """
    menu: str | None = None
    list_only = False
    help_only = False
    select_id: str | None = None
    extra: list[str] = []
    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg == "--":
            extra.extend(argv[index + 1 :])
            break
        if arg in ("-h", "--help"):
            return None, False, True, None, []
        if arg == "--list":
            list_only = True
        elif arg in ("--menu", "--select"):
            if index + 1 >= len(argv):
                raise ValueError(f"{arg} requires a value")
            if arg == "--menu":
                menu = argv[index + 1]
            else:
                select_id = argv[index + 1]
            index += 1
        else:
            raise ValueError(f"unknown option: {arg}")
        index += 1
    return menu, list_only, help_only, select_id, extra


def interactive_select(entries: Sequence[Entry], io: Mapping[str, object] | None = None) -> Entry | None:
    """Prompt for a numbered or named entry; require a TTY by default.

    Args:
        entries: Catalog to display and search.
        io: Optional stdio overrides for deterministic tests (``isTTY``,
            ``print``, ``question``).

    Returns:
        Chosen entry, or None on quit or EOF.

    Raises:
        RuntimeError: When stdin is not a terminal and no test io is provided.
    """
    io = io or {}
    is_tty = io.get("isTTY", bool(sys.stdin.isatty()))
    if not is_tty:
        raise RuntimeError("interactive selection needs a terminal; use --list or --select <id>")
    printer = io.get("print", print)
    ask = io.get("question")
    assert callable(printer)
    printer(render_menu(entries))
    if ask is None:
        try:
            answer = input("Select [number or id, q to quit]: ").strip()
        except EOFError:
            return None
        if answer.lower() in ("q", "quit"):
            return None
        return resolve_entry(entries, answer)
    while True:
        try:
            answer = str(ask("Select [number or id, q to quit]: ")).strip()
        except EOFError:
            return None
        if not answer:
            continue
        if answer.lower() in ("q", "quit"):
            return None
        entry = resolve_entry(entries, answer)
        if entry:
            return entry
        printer(f"Unknown or ambiguous selection: {answer}")


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entry point; returns the spawned wizard's exit status.

    Args:
        argv: Optional argument sequence; defaults to sys.argv[1:].
    """
    try:
        menu, list_only, help_only, select_id, extra = parse_args(sys.argv[1:] if argv is None else argv)
    except ValueError as error:
        print(f"[menu] {error}", file=sys.stderr)
        return 1
    if help_only or not (sys.argv[1:] if argv is None else argv):
        print(HELP)
        return 0
    if menu != "wizards":
        print("[menu] unknown --menu; expected: wizards", file=sys.stderr)
        return 1
    if list_only:
        print(render_menu(CATALOG))
        return 0
    try:
        entry = resolve_entry(CATALOG, select_id) if select_id is not None else interactive_select(CATALOG)
    except RuntimeError as error:
        print(f"[menu] {error}", file=sys.stderr)
        return 1
    if entry is None:
        if select_id is not None:
            print(f"[menu] unknown entry: {select_id} (use --list to see ids)", file=sys.stderr)
            return 1
        return 0
    command, args, env = build_invocation(entry, extra)
    print(f"[menu] {entry.id}: {command} {' '.join(args)}")
    result = subprocess.run([command, *args], cwd=ROOT, env=env, check=False)
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
