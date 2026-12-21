"""Deterministic checks for the Phase 0 wizard catalog and helpers.

These tests never launch Neovim. Run with::

    PYTHONPATH=prototypes/phase0 python3 -m unittest discover \
        -s prototypes/phase0/tests -p 'test_phase0_wizard.py'
"""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import catalog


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

    def test_render_includes_steps_and_commands(self) -> None:
        case = catalog.CASES[0]
        rendered = case.render()
        self.assertIn(case.case_id, rendered)
        self.assertIn("1. ", rendered)
        self.assertIn(case.commands[0], rendered)

    def test_fixture_is_self_contained(self) -> None:
        case = catalog.CASES[0]
        with tempfile.TemporaryDirectory() as directory:
            path = case.write_fixture(Path(directory))
            text = path.read_text(encoding="utf-8")
        self.assertEqual(path.name, f"{case.case_id}.txt")
        self.assertIn("Steps:", text)
        self.assertIn("Repeatable commands", text)
        self.assertIn(case.commands[0], text)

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
        case = catalog.CASES[0]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.jsonl"
            catalog.append_result(path, catalog.make_result(case, "pass", "ok"))
            self.assertEqual(catalog.recorded_case_ids(path), {case.case_id})
            self.assertNotIn(case, catalog.select_cases(resume_path=path))

    def test_only_and_tier_filters(self) -> None:
        case = catalog.CASES[-1]
        self.assertEqual(catalog.select_cases(only=[case.case_id]), (case,))
        tiers = {selected.tier for selected in catalog.select_cases(tier="layout")}
        self.assertEqual(tiers, {"layout"})


if __name__ == "__main__":
    unittest.main()
