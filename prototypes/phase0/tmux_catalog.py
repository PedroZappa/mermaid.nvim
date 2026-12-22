"""Pure catalog and helpers for the opt-in tmux passthrough assessment wizard.

This module performs no process launching and no terminal I/O so deterministic
tests can assert its structure without starting Neovim. The procedure narrative
lives in ``docs/phase0_tmux_MANUAL.md``; this module is its case catalog.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, Mapping

RESULT_VERSION = 1
VALID_STATUSES = frozenset({"pass", "fail", "skip", "note"})

VERDICT_ALIASES: Mapping[str, str] = {
    "p": "pass",
    "pass": "pass",
    "f": "fail",
    "fail": "fail",
    "s": "skip",
    "skip": "skip",
    "n": "note",
    "note": "note",
    "r": "relaunch",
    "relaunch": "relaunch",
    "q": "quit",
    "quit": "quit",
}


@dataclass(frozen=True)
class TmuxCase:
    """One tmux passthrough assessment case.

    Attributes:
        case_id: Stable identifier used by --only and result logs.
        tier: Baseline, layout or stress.
        complexity: Monotonically increasing difficulty annotation.
        title: Short human-readable title.
        steps: Ordered manual verification instructions.
        expected: Observable pass criterion.
        commands: Complete, self-contained commands for a fresh Neovim session.
    """

    case_id: str
    tier: str
    complexity: int
    title: str
    steps: tuple[str, ...]
    expected: str
    commands: tuple[str, ...]

    def render(self) -> str:
        """Render a complete self-contained case block for terminal and buffer.

        Returns:
            Multiline case text with steps, expected check, full command
            sequence, procedure reference and focused rerun command.
        """
        lines = [
            f"CASE {self.case_id} — {self.title}",
            f"Tier: {self.tier} (complexity {self.complexity})",
            f"Expected: {self.expected}",
            "",
            "Manual test sequence:",
        ]
        lines.extend(f"  {index}. {step}" for index, step in enumerate(self.steps, 1))
        lines.extend(["", "Commands to run in this Neovim buffer:"])
        lines.extend(f"  {command}" for command in self.commands)
        lines.extend([
            "",
            "Full procedure: docs/phase0_tmux_MANUAL.md",
            "Return with :q when done, then record the verdict in the wizard.",
            f"Rerun this case: python3 scripts/tmux_wizard.py --run --only {self.case_id}",
        ])
        return "\n".join(lines)

    def write_fixture(self, directory: Path) -> Path:
        """Write the self-contained fixture file for this case.

        Args:
            directory: Directory in which to create the fixture.

        Returns:
            Path of the written fixture file.
        """
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / f"{self.case_id}.txt"
        path.write_text(self.render() + "\n", encoding="utf-8")
        return path


CASES: tuple[TmuxCase, ...] = (
    TmuxCase(
        case_id="TM1.1",
        tier="baseline",
        complexity=1,
        title="tmux passthrough diagnostics",
        steps=(
            "Launch Neovim inside tmux with the prototype init file.",
            "Run :ProbeTmuxDiag and inspect /tmp/mermaid-phase0-tmux.txt.",
        ),
        expected=(
            "installed=true, supported=true, row_offset/col_offset match the pane; "
            "NO_RESPONSE in raw_apc_response is expected through tmux 3.8a."
        ),
        commands=(":ProbeTmuxDiag",),
    ),
    TmuxCase(
        case_id="TM1.2",
        tier="baseline",
        complexity=2,
        title="Fixed PNG renders inside tmux",
        steps=(
            "Run :ProbeShow 3 5 then :ProbeStatus.",
            "Confirm the four-quadrant PNG appears at screen row 3, column 5.",
        ),
        expected=(
            "A four-quadrant PNG with a white crosshair renders at row 3, column 5, "
            "scaled to 40x12 cells; :ProbeStatus reports col=5 (needs >=45 columns)."
        ),
        commands=(":ProbeShow 3 5", ":ProbeStatus", ":echo &columns"),
    ),
    TmuxCase(
        case_id="TM1.3",
        tier="baseline",
        complexity=3,
        title="DCS passthrough framing",
        steps=(
            "Start capture, show the fixed PNG, then run :ProbeDump (which stops capture and writes the file).",
            "Inspect /tmp/mermaid-phase0-capture.txt for tmux DCS framing; the PNG stays at row 3, column 5.",
        ),
        expected=(
            "Captured sequences start with \\27Ptmux; and contain doubled ESC "
            "bytes (\\27\\27[3;5H and \\27\\27_G); the demo buffer stays visible "
            "and the PNG remains at row 3, column 5."
        ),
        commands=(":ProbeCapture", ":ProbeShow 3 5", ":ProbeDump"),
    ),
    TmuxCase(
        case_id="TM1.4",
        tier="baseline",
        complexity=4,
        title="Delete and clear all images",
        steps=(
            "Run :ProbeShow 3 5, then :ProbeDestroy and :ProbeStatus.",
            "Run :lua vim.ui.img.del(math.huge) and confirm no image remains.",
        ),
        expected="The image disappears, the tracker is empty, and no stale placement remains in the pane.",
        commands=(
            ":ProbeShow 3 5", ":ProbeDestroy", ":ProbeStatus", ":lua vim.ui.img.del(math.huge)",
        ),
    ),
    TmuxCase(
        case_id="TM2.1",
        tier="layout",
        complexity=5,
        title="Buffer-anchored placement inside tmux",
        steps=(
            "On line 6, run :ProbeShowAt then :ProbeSync.",
            "Confirm the image top-left aligns with the first Mermaid fence.",
        ),
        expected=(
            "The image lands inside the Neovim pane at the first fenced block with "
            "the pane offset applied. Attach /tmp/mermaid-phase0-anchor.txt if misplaced."
        ),
        commands=("6G", ":ProbeShowAt", ":ProbeSync", ":ProbeWinDiag"),
    ),
    TmuxCase(
        case_id="TM2.2",
        tier="layout",
        complexity=6,
        title="Scroll alignment and off-screen lifecycle",
        steps=(
            "Set up an anchored image as in TM2.1.",
            "Scroll down until the source line leaves the screen, then scroll back.",
        ),
        expected=(
            "The image follows its source line, disappears cleanly off-screen, "
            "and reappears at the correct off-set position with no bottom-row ghost."
        ),
        commands=("6G", ":ProbeShowAt", ":ProbeSync", "<C-d>", "G", "gg"),
    ),
    TmuxCase(
        case_id="TM2.3",
        tier="layout",
        complexity=7,
        title="Two Neovim windows in one tmux pane",
        steps=(
            "Set up an anchored image as in TM2.1.",
            "Run :vsplit and :ProbeShowAt in the new window, then :ProbeWinDiag.",
            "Close one window with :q and check :ProbeStatus in the remaining window.",
        ),
        expected="Each Neovim window keeps its own aligned image; closing one leaves no orphaned placement.",
        commands=(
            "6G", ":ProbeShowAt", ":ProbeSync", ":vsplit", ":ProbeShowAt",
            ":ProbeWinDiag", ":q", ":ProbeStatus",
        ),
    ),
    TmuxCase(
        case_id="TM2.4",
        tier="layout",
        complexity=8,
        title="Pane offset after a tmux split",
        steps=(
            "Create a second tmux pane to the right of Neovim with :!tmux split-window -h.",
            "Run :ProbeTmuxDiag to refresh the pane offset, then :ProbeShow 3 5.",
        ),
        expected=(
            "col_offset increases by the tmux pane width and the PNG lands at "
            "row 3, column 5 inside the Neovim pane, not in the sibling pane."
        ),
        commands=(":!tmux split-window -h", ":ProbeTmuxDiag", ":ProbeShow 3 5"),
    ),
    TmuxCase(
        case_id="TM3.1",
        tier="stress",
        complexity=9,
        title="Concealment and virtual-line spacing",
        steps=(
            "On line 6, run :ProbeShowAt and :ProbeSync.",
            "Run :ProbeConceal then :ProbeVirtLines 12 and inspect surrounding text.",
        ),
        expected=(
            "Mermaid source hides, 12 blank rows reserve space, the image does not "
            "overlap text, and buffer contents are unchanged."
        ),
        commands=("6G", ":ProbeShowAt", ":ProbeSync", ":ProbeConceal", ":ProbeVirtLines 12"),
    ),
    TmuxCase(
        case_id="TM3.2",
        tier="stress",
        complexity=10,
        title="Image byte replacement through passthrough",
        steps=(
            "On line 6, run :ProbeShowAt and :ProbeSync.",
            "Run :ProbeReplace and look for a second or stale placement.",
        ),
        expected="The 8x4 fixture replaces the 48x24 fixture at the same source line with no leftover image.",
        commands=("6G", ":ProbeShowAt", ":ProbeSync", ":ProbeReplace"),
    ),
    TmuxCase(
        case_id="TM3.3",
        tier="stress",
        complexity=11,
        title="Destroy all and exit cleanly",
        steps=(
            "On line 6, run :ProbeShowAt and :ProbeSync.",
            "Run :ProbeDestroyAll then :qa! and inspect the outer tmux terminal.",
        ),
        expected="All images disappear before exit and no image survives in the outer terminal.",
        commands=("6G", ":ProbeShowAt", ":ProbeSync", ":ProbeDestroyAll", ":qa!"),
    ),
)


def parse_verdict(raw: str) -> str | None:
    """Parse one operator verdict token.

    Args:
        raw: Input such as ``p``, ``pass``, ``[f]ail`` or ``q``.

    Returns:
        Canonical verdict, or None when not recognised.
    """
    token = raw.strip().lower().lstrip("[").split("]", 1)[0].split(None, 1)[0]
    return VERDICT_ALIASES.get(token)


def make_result(
    case: TmuxCase,
    status: str,
    note: str | None = None,
    timestamp: str | None = None,
) -> dict[str, object]:
    """Build one machine-readable result record.

    Args:
        case: The case being reported.
        status: Canonical status from parse_verdict.
        note: Optional reason or observation.
        timestamp: ISO timestamp; generated when omitted.

    Returns:
        A JSON-serialisable result record.
    """
    if status not in VALID_STATUSES:
        raise ValueError(f"invalid status: {status}")
    if timestamp is None:
        timestamp = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    record: dict[str, object] = {
        "version": RESULT_VERSION,
        "timestamp": timestamp,
        "case_id": case.case_id,
        "status": status,
        "title": case.title,
        "tier": case.tier,
    }
    if note:
        record["note"] = note
    return record


def append_result(path: Path, record: Mapping[str, object]) -> None:
    """Append one JSON line to a results log.

    Args:
        path: Results JSONL file.
        record: Record produced by make_result.
    """
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(record, ensure_ascii=False) + "\n")


def passed_case_ids(path: Path) -> set[str]:
    """Read case ids whose latest recorded verdict is a pass.

    Args:
        path: Results JSONL file; a missing file yields an empty set.

    Returns:
        Set of case ids already passed.
    """
    if not path.exists():
        return set()
    latest: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        record = json.loads(line)
        case_id = record.get("case_id")
        status = record.get("status")
        if isinstance(case_id, str) and isinstance(status, str):
            latest[case_id] = status
    return {case_id for case_id, status in latest.items() if status == "pass"}


def select_cases(
    only: Iterable[str] = (),
    tier: str | None = None,
    resume_path: Path | None = None,
) -> tuple[TmuxCase, ...]:
    """Filter the catalog by id, tier and resume state.

    Args:
        only: Explicit case ids; empty means all.
        tier: Tier name to restrict to; None means all tiers.
        resume_path: Results file whose passed ids are skipped.

    Returns:
        Cases in catalog order.
    """
    only_set = {item.strip() for item in only if item.strip()}
    passed = passed_case_ids(resume_path) if resume_path else set()
    selected: list[TmuxCase] = []
    for case in CASES:
        if only_set and case.case_id not in only_set:
            continue
        if tier and case.tier != tier:
            continue
        if case.case_id in passed:
            continue
        selected.append(case)
    return tuple(selected)
