"""Pure catalog and helpers for the Phase 0 manual verification wizard.

This module intentionally performs no process launching and no terminal I/O so
that tests can import and assert its structure without starting Neovim. The
procedure narrative lives in ``docs/phase0_MANUAL.md``; this module is its
machine-readable case catalog.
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
class Case:
    """One manual verification case.

    Attributes:
        case_id: Stable identifier used in the JSONL log.
        tier: Baseline, layout or stress.
        complexity: Monotonically increasing difficulty annotation.
        title: Short human-readable title.
        steps: Ordered operator steps.
        expected: Observable pass criterion.
        commands: Neovim commands that exercise the case.
    """

    case_id: str
    tier: str
    complexity: int
    title: str
    steps: tuple[str, ...]
    expected: str
    commands: tuple[str, ...]

    def render(self) -> str:
        """Render the case with numbered steps and repeatable commands.

        Returns:
            A multiline string suitable for printing before and after launch.
        """
        lines = [
            f"CASE {self.case_id} — {self.title}",
            f"Tier: {self.tier} (complexity {self.complexity})",
            f"Expected: {self.expected}",
            "",
            "Steps:",
        ]
        lines.extend(f"  {index}. {step}" for index, step in enumerate(self.steps, 1))
        lines.extend(["", "Repeatable commands:"])
        lines.extend(f"  {command}" for command in self.commands)
        return "\n".join(lines)

    def write_fixture(self, directory: Path) -> Path:
        """Write a self-contained fixture file for this case.

        Args:
            directory: Directory in which to create the fixture.

        Returns:
            Path of the written fixture file.
        """
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / f"{self.case_id}.txt"
        header = [
            f"CASE {self.case_id} — {self.title}",
            f"Tier: {self.tier} (complexity {self.complexity})",
            f"Expected: {self.expected}",
            "",
            "Steps:",
        ]
        numbered = [f"  {index}. {step}" for index, step in enumerate(self.steps, 1)]
        commands = ["", "Repeatable commands (Neovim):"]
        commands.extend(f"  {command}" for command in self.commands)
        path.write_text("\n".join(header + numbered + commands) + "\n", encoding="utf-8")
        return path


CASES: tuple[Case, ...] = (
    Case(
        case_id="T1.1",
        tier="baseline",
        complexity=1,
        title="Terminal graphics capability",
        steps=(
            "Launch a fresh Neovim with the prototype init file.",
            "Run :ProbeSupport and read the notification.",
            "Optionally run :ProbeDiag and inspect /tmp/mermaid-phase0-diag.txt.",
        ),
        expected=(
            "A reply is received. EINVAL from Neovim's query is inconclusive "
            "but non-blocking; no reply means unsupported."
        ),
        commands=(":ProbeSupport", ":ProbeDiag"),
    ),
    Case(
        case_id="T1.2",
        tier="baseline",
        complexity=2,
        title="PNG renders at a fixed screen position",
        steps=(
            "Launch a fresh Neovim with the prototype init file.",
            "Run :ProbeShow 3 5.",
        ),
        expected="A four-quadrant PNG with a white crosshair appears at screen row 3, column 5, scaled to 40x12 cells.",
        commands=(":ProbeShow 3 5",),
    ),
    Case(
        case_id="T1.3",
        tier="baseline",
        complexity=3,
        title="Tracked image status",
        steps=(
            "After T1.2, run :ProbeStatus.",
            "Confirm the reported options match the placement.",
        ),
        expected="One tracked image with row=3, col=5, width=40, height=12, zindex=50.",
        commands=(":ProbeStatus",),
    ),
    Case(
        case_id="T1.4",
        tier="baseline",
        complexity=4,
        title="Flicker-free repositioning",
        steps=(
            "After T1.2, run :ProbeMove 10 20.",
            "Watch for duplicates or a cursor jump.",
        ),
        expected="The image moves to row 10, column 20 without flicker or duplication.",
        commands=(":ProbeMove 10 20",),
    ),
    Case(
        case_id="T1.5",
        tier="baseline",
        complexity=5,
        title="Single image deletion",
        steps=(
            "Run :ProbeDestroy, then :ProbeStatus.",
            "Run :ProbeDestroy a second time.",
        ),
        expected="The image disappears, the tracker is empty, and the second deletion produces no error.",
        commands=(":ProbeDestroy", ":ProbeStatus"),
    ),
    Case(
        case_id="T2.1",
        tier="layout",
        complexity=6,
        title="Buffer-anchored placement",
        steps=(
            "Put the cursor on line 6 in the first Mermaid block.",
            "Run :ProbeShowAt then :ProbeSync.",
        ),
        expected="The image top-left aligns with the first line of the fenced block.",
        commands=("6G", ":ProbeShowAt", ":ProbeSync"),
    ),
    Case(
        case_id="T2.2",
        tier="layout",
        complexity=7,
        title="Scroll alignment and off-screen lifecycle",
        steps=(
            "After T2.1, scroll with Ctrl-D and Ctrl-U.",
            "Scroll until the source line leaves the screen, then scroll back.",
        ),
        expected=(
            "The image follows the source line, disappears cleanly off-screen "
            "and reappears without a bottom-row ghost."
        ),
        commands=("<C-d>", "<C-u>", "gg", "G"),
    ),
    Case(
        case_id="T2.2b",
        tier="layout",
        complexity=8,
        title="Stable extmark anchor",
        steps=(
            "After T2.1, insert several lines above the diagram while sync is active.",
            "Observe which document position the image follows.",
        ),
        expected="The image follows the diagram via its extmark anchor, not the original line number.",
        commands=("O<text><Esc>",),
    ),
    Case(
        case_id="T2.3",
        tier="layout",
        complexity=9,
        title="Two windows showing the same buffer",
        steps=(
            "Run :vsplit.",
            "Run :ProbeShowAt in the new window.",
        ),
        expected="Each window shows its own image at its own source line; neither leaks into the other window.",
        commands=(":vsplit", ":ProbeShowAt"),
    ),
    Case(
        case_id="T2.4",
        tier="layout",
        complexity=10,
        title="Split resize",
        steps=(
            "After T2.3, resize the split.",
            "Compare both image positions with their source lines.",
        ),
        expected="Both images stay aligned; no detached duplicates appear.",
        commands=(":vertical resize 60",),
    ),
    Case(
        case_id="T2.5",
        tier="layout",
        complexity=11,
        title="Terminal window resize",
        steps=(
            "With an anchored image visible, resize the terminal window.",
            "Check image alignment afterwards.",
        ),
        expected="The image stays aligned and no cursor jump occurs.",
        commands=(":ProbeSync",),
    ),
    Case(
        case_id="T3.1",
        tier="stress",
        complexity=12,
        title="Mermaid source concealment",
        steps=(
            "Put the cursor inside the first Mermaid block.",
            "Run :ProbeConceal and read the notification.",
            "Move the cursor outside the block, then back inside.",
        ),
        expected=(
            "Notification reports rows 4-8 (0-indexed); source hides outside "
            "the block and the cursor line is revealed inside it; buffer is unchanged."
        ),
        commands=("6G", ":ProbeConceal"),
    ),
    Case(
        case_id="T3.2",
        tier="stress",
        complexity=13,
        title="Virtual-line space reservation",
        steps=(
            "With an anchored image visible, run :ProbeVirtLines 12.",
            "Inspect the text below the diagram.",
        ),
        expected="Twelve blank rows appear and text below no longer overlaps the image.",
        commands=(":ProbeVirtLines 12",),
    ),
    Case(
        case_id="T3.3",
        tier="stress",
        complexity=14,
        title="Image byte replacement",
        steps=(
            "Show an anchored image, then run :ProbeReplace.",
            "Look for a second image or a stale placement.",
        ),
        expected="The 8x4 fixture replaces the 48x24 fixture at the same source line with no leftover image.",
        commands=(":ProbeShowAt", ":ProbeReplace"),
    ),
    Case(
        case_id="T3.4",
        tier="stress",
        complexity=15,
        title="Destroy all and exit",
        steps=(
            "Run :ProbeDestroyAll.",
            "Run :qa! and inspect the terminal after Neovim exits.",
        ),
        expected="All images disappear before exit and no image survives Neovim exit.",
        commands=(":ProbeDestroyAll", ":qa!"),
    ),
    Case(
        case_id="T3.5",
        tier="stress",
        complexity=16,
        title="Window close cleanup",
        steps=(
            "Create two windows and show an anchored image in each.",
            "Close one window with :q.",
            "Check :ProbeStatus in the remaining window.",
        ),
        expected="No orphaned placement remains in the closed window; the other image stays aligned.",
        commands=(":vsplit", ":ProbeShowAt", ":ProbeSync", ":q", ":ProbeStatus"),
    ),
)


def parse_verdict(raw: str) -> str | None:
    """Parse an operator verdict token.

    Args:
        raw: Input such as ``p``, ``pass``, ``[f]ail`` or ``q``.

    Returns:
        Canonical verdict, or None when the input is not recognised.
    """
    token = raw.strip().lower().lstrip("[").split("]", 1)[0].split(None, 1)[0]
    return VERDICT_ALIASES.get(token)


def make_result(
    case: Case,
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
        A JSON-serialisable record with version, timestamp and case metadata.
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


def recorded_case_ids(path: Path) -> set[str]:
    """Read case ids that already have a verdict.

    Args:
        path: Results JSONL file; a missing file yields an empty set.

    Returns:
        Set of recorded case ids.
    """
    if not path.exists():
        return set()
    ids: set[str] = set()
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        record = json.loads(line)
        case_id = record.get("case_id")
        if isinstance(case_id, str):
            ids.add(case_id)
    return ids


def select_cases(
    only: Iterable[str] = (),
    tier: str | None = None,
    resume_path: Path | None = None,
) -> tuple[Case, ...]:
    """Filter the catalog by id, tier and resume state.

    Args:
        only: Explicit case ids; empty means all.
        tier: Tier name to restrict to; None means all tiers.
        resume_path: Results file whose recorded ids are skipped.

    Returns:
        Cases in catalog order.
    """
    only_set = {item.strip() for item in only if item.strip()}
    recorded = recorded_case_ids(resume_path) if resume_path else set()
    selected: list[Case] = []
    for case in CASES:
        if only_set and case.case_id not in only_set:
            continue
        if tier and case.tier != tier:
            continue
        if case.case_id in recorded:
            continue
        selected.append(case)
    return tuple(selected)
