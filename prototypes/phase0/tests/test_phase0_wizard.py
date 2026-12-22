"""Deterministic checks for the Phase 0 wizard catalog and helpers.

These tests never launch Neovim. Run with::

    PYTHONPATH=prototypes/phase0 python3 -m unittest discover \
        -s prototypes/phase0/tests -p 'test_phase0_wizard.py'
"""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import catalog

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
import phase0_wizard  # noqa: E402


class CatalogStructureTests(unittest.TestCase):
    """Assert the escalating catalog is complete and self-contained."""

    def test_case_ids_unique(self) -> None:
        ids = [case.case_id for case in catalog.CASES]
        self.assertEqual(len(ids), len(set(ids)))

    def test_expected_tiers(self) -> None:
        self.assertEqual({case.tier for case in catalog.CASES}, {"baseline", "layout", "stress"})

    def test_complexity_is_monotonic(self) -> None:
        complexities = [case.complexity for case in catalog.CASES]
        self.assertEqual(complexities, sorted(complexities))
        self.assertEqual(len(complexities), len(set(complexities)))

    def test_every_case_is_complete(self) -> None:
        for case in catalog.CASES:
            with self.subTest(case=case.case_id):
                self.assertTrue(case.title)
                self.assertTrue(case.steps)
                self.assertTrue(case.commands)
                self.assertTrue(case.expected)
                self.assertGreater(case.complexity, 0)

    def test_catalog_does_not_launch_processes(self) -> None:
        self.assertFalse(hasattr(catalog, "subprocess"))


class CatalogHelperTests(unittest.TestCase):
    """Assert rendering, fixtures, verdicts and result logging."""

    def test_render_includes_complete_command_sequence(self) -> None:
        for case in catalog.CASES:
            with self.subTest(case=case.case_id):
                rendered = case.render()
                self.assertIn(f"CASE {case.case_id} — {case.title}", rendered)
                self.assertIn("Manual test sequence:", rendered)
                self.assertIn("1. ", rendered)
                self.assertIn("Commands to run in this Neovim buffer:", rendered)
                command_lines = [f"  {command}" for command in case.commands]
                self.assertIn("\n".join(command_lines), rendered)
                self.assertIn("Full procedure: docs/phase0_MANUAL.md", rendered)
                self.assertIn(f"--only {case.case_id}", rendered)

    def test_fixture_is_self_contained(self) -> None:
        case = catalog.CASES[0]
        with tempfile.TemporaryDirectory() as directory:
            path = case.write_fixture(Path(directory))
            text = path.read_text(encoding="utf-8")
        self.assertEqual(path.name, f"{case.case_id}.txt")
        self.assertEqual(text, case.render() + "\n")

    def test_dependent_cases_include_setup_commands(self) -> None:
        dependent = (":ProbeMove", ":ProbeDestroy", ":ProbeStatus", ":ProbeVirtLines",
                     ":ProbeReplace", ":ProbeSync", "<C-d>", ":vertical resize", ":q")
        for case in catalog.CASES:
            with self.subTest(case=case.case_id):
                needs_setup = any(cmd.startswith(dependent) for cmd in case.commands)
                if needs_setup:
                    self.assertTrue(
                        any(cmd.startswith(":ProbeShow") for cmd in case.commands),
                        "case relies on state from a previous Neovim session",
                    )
                    self.assertLess(
                        next(i for i, cmd in enumerate(case.commands) if cmd.startswith(":ProbeShow")),
                        next(i for i, cmd in enumerate(case.commands) if cmd.startswith(dependent)),
                    )

    def test_parse_verdict_aliases(self) -> None:
        expected = {
            "p": "pass",
            "[p]ass": "pass",
            "pass": "pass",
            "f": "fail",
            "[f]ail": "fail",
            "s": "skip",
            "[s]kip": "skip",
            "n": "note",
            "r": "relaunch",
            "q": "quit",
        }
        for raw, canonical in expected.items():
            with self.subTest(raw=raw):
                self.assertEqual(catalog.parse_verdict(raw), canonical)
        self.assertIsNone(catalog.parse_verdict("maybe"))

    def test_make_result_shape(self) -> None:
        case = catalog.CASES[0]
        record = catalog.make_result(case, "pass", timestamp="2026-12-21T00:00:00Z")
        self.assertEqual(record["version"], 1)
        self.assertEqual(record["case_id"], case.case_id)
        self.assertEqual(record["status"], "pass")
        self.assertEqual(record["tier"], case.tier)
        self.assertNotIn("note", record)
        with self.assertRaises(ValueError):
            catalog.make_result(case, "unknown")

    def test_results_log_and_resume(self) -> None:
        passed_case = catalog.CASES[0]
        failed_case = catalog.CASES[2]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.jsonl"
            catalog.append_result(path, catalog.make_result(passed_case, "pass", "ok"))
            catalog.append_result(path, catalog.make_result(failed_case, "fail", "no image"))
            self.assertEqual(catalog.passed_case_ids(path), {passed_case.case_id})
            remaining = catalog.select_cases(resume_path=path)
            self.assertNotIn(passed_case, remaining)
            self.assertIn(failed_case, remaining)

    def test_only_and_tier_filters(self) -> None:
        case = catalog.CASES[-1]
        self.assertEqual(catalog.select_cases(only=[case.case_id]), (case,))
        tiers = {selected.tier for selected in catalog.select_cases(tier="layout")}
        self.assertEqual(tiers, {"layout"})

    def test_fixture_has_no_code_fences(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            for case in catalog.CASES:
                with self.subTest(case=case.case_id):
                    text = case.write_fixture(Path(directory)).read_text(encoding="utf-8")
                    self.assertNotIn("```", text)
                    self.assertNotIn("~~~", text)

    def test_launch_neovim_passes_case_fixture(self) -> None:
        fixture = Path("/tmp/mermaid-phase0-wizard/T3.1.txt")
        with patch.object(phase0_wizard.subprocess, "run", return_value=SimpleNamespace(returncode=0)) as run:
            status = phase0_wizard.launch_neovim(fixture)
        self.assertEqual(status, 0)
        run.assert_called_once()
        argv = run.call_args.args[0]
        self.assertEqual(argv[:2], ["nvim", "-u"])
        self.assertEqual(Path(argv[2]), phase0_wizard.INIT_FILE)
        self.assertEqual(run.call_args.kwargs["cwd"], phase0_wizard.ROOT)
        self.assertEqual(run.call_args.kwargs["env"]["MERMAID_PHASE0_CASE_FILE"], str(fixture))


if __name__ == "__main__":
    unittest.main()
