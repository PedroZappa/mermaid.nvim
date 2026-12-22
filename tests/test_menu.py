"""Deterministic checks for the opt-in wizard menu catalog.

These tests never launch Neovim or a wizard. Run with::

    python3 -m unittest discover -s tests -p 'test_menu.py'
"""

from __future__ import annotations

import io
import os
import re
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import menu

ROOT = Path(__file__).resolve().parent.parent


class MenuCatalogTests(unittest.TestCase):
    """Assert catalog integrity and Makefile alias agreement."""

    def test_ids_unique(self) -> None:
        ids = [entry.id for entry in menu.CATALOG]
        self.assertEqual(len(ids), len(set(ids)))

    def test_local_entry_scripts_exist(self) -> None:
        for entry in menu.CATALOG:
            with self.subTest(entry=entry.id):
                self.assertTrue((ROOT / entry.args[0]).is_file())

    def test_makefile_aliases_match_catalog(self) -> None:
        makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
        match = re.search(r"^([a-z0-9-]+(?:\s+[a-z0-9-]+)*):\s*;\s*@\$\(PYTHON\) \$\(MENU\)", makefile, re.M)
        self.assertIsNotNone(match, "hidden alias block missing from Makefile")
        aliases = set((match.group(1) if match else "").split())
        self.assertEqual(aliases, {entry.id for entry in menu.CATALOG})

    def test_render_menu_groups_and_numbers_entries(self) -> None:
        rendered = menu.render_menu(menu.CATALOG)
        self.assertIn("== phase0 ==", rendered)
        for index, entry in enumerate(menu.CATALOG, 1):
            self.assertIn(f"{index:2d}) {entry.id}", rendered)
            self.assertIn(entry.title, rendered)

    def test_resolve_entry_pure(self) -> None:
        self.assertEqual(menu.resolve_entry(menu.CATALOG, "1"), menu.CATALOG[0])
        self.assertEqual(menu.resolve_entry(menu.CATALOG, "wizard"), menu.CATALOG[0])
        self.assertEqual(menu.resolve_entry(menu.CATALOG, "tmux"), menu.CATALOG[1])
        self.assertIsNone(menu.resolve_entry(menu.CATALOG, ""))
        self.assertIsNone(menu.resolve_entry(menu.CATALOG, "0"))
        self.assertIsNone(menu.resolve_entry(menu.CATALOG, "99"))
        self.assertIsNone(menu.resolve_entry(menu.CATALOG, "unknown"))

    def test_build_invocation_forwards_extras_and_honours_override(self) -> None:
        entry = menu.CATALOG[0]
        command, args, env = menu.build_invocation(entry, ["--list"])
        self.assertEqual(command, os.environ.get("PYTHON", "python3"))
        self.assertEqual(args, [*entry.args, "--list"])
        self.assertEqual(env.get("NVIM"), os.environ.get("NVIM"))
        with patch.dict(os.environ, {"PYTHON": "python3.12"}):
            command_override, _, _ = menu.build_invocation(entry)
        self.assertEqual(command_override, "python3.12")

    def test_parse_args_forwards_extras(self) -> None:
        self.assertEqual(menu.parse_args(["--menu", "wizards", "--list"]), ("wizards", True, False, None, []))
        self.assertEqual(
            menu.parse_args(["--menu", "wizards", "--select", "wizard", "--", "--only", "TM1.1"]),
            ("wizards", False, False, "wizard", ["--only", "TM1.1"]),
        )
        self.assertEqual(menu.parse_args(["--help"]), (None, False, True, None, []))
        with self.assertRaises(ValueError):
            menu.parse_args(["--bogus"])

    def test_cli_help_and_list_without_launching(self) -> None:
        out = io.StringIO()
        with redirect_stdout(out), redirect_stderr(io.StringIO()), patch.object(menu.subprocess, "run") as run:
            self.assertEqual(menu.main(["--help"]), 0)
            self.assertEqual(menu.main(["--menu", "wizards", "--list"]), 0)
            self.assertEqual(menu.main(["--menu", "wizards", "--select", "unknown"]), 1)
        run.assert_not_called()
        self.assertIn("Usage:", out.getvalue())
        self.assertIn("tmux-wizard", out.getvalue())

    def test_cli_select_launches_entry(self) -> None:
        with redirect_stdout(io.StringIO()), patch.object(
            menu.subprocess, "run", return_value=SimpleNamespace(returncode=0)
        ) as run:
            status = menu.main(["--menu", "wizards", "--select", "tmux-wizard", "--", "--resume"])
        self.assertEqual(status, 0)
        run.assert_called_once()
        argv = run.call_args.args[0]
        self.assertEqual(argv[:3], ["python3", "scripts/tmux_wizard.py", "--run"])
        self.assertEqual(argv[3:], ["--resume"])
        self.assertEqual(run.call_args.kwargs["cwd"], ROOT)


if __name__ == "__main__":
    unittest.main()
