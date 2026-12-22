# Phase 0 manual verification procedure

Opt-in only. This is not part of `make check` and never runs in CI. It exists because mocked and headless tests cannot validate image placement.

All 16 cases have recorded passes in `phase0-results.jsonl` from direct Ghostty; Phase 0 is signed off. This procedure remains available for regression checks and for validating additional terminals.

## Wizard

An optional wizard drives these cases, prints each case before and after launching Neovim, and appends the same JSONL verdicts described below. For tmux passthrough assessment, use the separate opt-in wizard in `docs/phase0_tmux_MANUAL.md`. Each launched Neovim also includes that case's numbered steps, expected check, **complete command sequence** (including all setup commands for a fresh session), procedure reference and focused rerun command at the bottom of its demo buffer, below the diagrams so line numbers and window geometry stay unchanged. Press `G` to read them, run the commands in order, then `:q` and record the verdict. It is never part of `make check` or CI.

```sh
make wizards                                 # catalog menu: pick or WIZARD=<id>
make wizard                                  # hidden alias for WIZARD=wizard
python3 scripts/phase0_wizard.py --list      # list the 16 cases
python3 scripts/phase0_wizard.py --run --tier stress
python3 scripts/phase0_wizard.py --run --only T3.1,T3.2
python3 scripts/phase0_wizard.py --run --resume
python3 scripts/phase0_wizard.py --run --no-launch   # operator already has Neovim open
python3 scripts/phase0_wizard.py --run --results /tmp/results.jsonl
```

`make wizards` delegates to the catalog in `scripts/menu.py`; `WIZARD=<id>` selects an entry directly and `ARGS` forwards extra arguments. Flags: `--run`, `--list`, `--only`, `--tier`, `--resume`, `--no-launch`, `--results`, `-h/--help`. `--resume` skips only cases whose latest verdict is `pass`, so failures are retried. The machine-readable catalog lives in `prototypes/phase0/catalog.py`; `make test-wizard` checks its structure (including that every case's command sequence is self-contained) without launching anything. Output is colored on a TTY; set `NO_COLOR=1` for plain output or `FORCE_COLOR=1` to force colors in a pipe.

## Known environment blocker

Raw `vim.ui.img` sequences are consumed by tmux; `prototypes/phase0/tmux_passthrough.lua` now wraps `nvim_ui_send` output in tmux DCS passthrough when `TMUX` is set, tmux ≥3.3 and `allow-passthrough` is `on`/`all`, and adds the pane offset to `screenpos()` coordinates. Run `:ProbeTmuxDiag` first inside tmux: it writes `/tmp/mermaid-phase0-tmux.txt` with wrapper state, pane offsets and the wrapped capability probe result. If `installed=true` and `supported=true`, the wizard cases can be run inside tmux; all 11 tmux assessment cases passed there (`docs/phase0_tmux_MANUAL.md`, `docs/phase0-tmux-results.jsonl`). Outside tmux, Ghostty answers Neovim 0.13's empty-payload query with `EINVAL: invalid data`; this does not block real image transmission. Ignore the EINVAL warning from `:ProbeSupport`.

## Prerequisites

- Neovim 0.13+ with `vim.ui.img`.
- A graphics-capable terminal: Kitty, Ghostty, WezTerm, Konsole, iTerm2 or Warp, at least 45 columns wide for T1.2 (`col=5` + `width=40`). Narrower Ghostty windows were observed clamping the placement to column 0.
- Inside tmux: tmux 3.3+ with `allow-passthrough on` (or `all`) is required; verify with `:ProbeTmuxDiag` before running cases.
- From the repository root, generate fixtures: `make fixtures`.
- Launch: `nvim -u prototypes/phase0/minimal_init.lua`.

The prototype creates an unsaved Markdown buffer with two Mermaid fenced blocks. It never writes to disk.

## Interpretation

- **Baseline** cases must pass before attempting later tiers.
- A failure in an early tier makes later results hard to interpret; stop and report.
- `[s]kip` is only for environment limits (no graphics terminal, no passthrough), never for a regression.

## Verdict protocol

Reply with one verdict per case:

- `[p]ass` — observed behaviour matched the check.
- `[f]ail` — observed behaviour did not match. Add a short reason.
- `[s]kip` — environment cannot exercise the case. Add the reason.
- `[n]ote` — observation that does not change pass/fail.
- `[r]elaunch` — restart Neovim with the same init file and repeat the case.
- `[q]uit` — stop; keep already-recorded verdicts.

Append each verdict as one JSON line to `docs/phase0-results.jsonl`:

```json
{"version":1,"timestamp":"2026-12-21T12:00:00Z","case_id":"T1.2","status":"pass","title":"PNG renders","tier":"baseline"}
```

Add `"note":"..."` for any non-pass verdict.

The tables below summarize each check. Run the complete command sequence printed by the wizard and embedded at the bottom of each Neovim buffer; it includes the setup needed in a fresh session so no case depends on a previous case's state.

## Tier 1 — baseline

| Case | Commands | Expected check |
|---|---|---|
| T1.1 | `:ProbeSupport` | A capability reply is received. `EINVAL` from Neovim's query is inconclusive but non-blocking; `false` (no reply) means skip the remaining cases and note the terminal/multiplexer. |
| T1.2 | `:ProbeShow 3 5`, `:ProbeStatus`, `:echo &columns` | A four-quadrant PNG with a white crosshair appears at screen row 3, column 5, scaled to 40×12 cells; `:ProbeStatus` reports `col=5`. `:ProbeShow` also writes `/tmp/mermaid-phase0-placement.txt` with the exact emitted sequences, opts and terminal dimensions — attach this file when reporting a failure. |
| T1.3 | `:ProbeShow 3 5`, then `:ProbeStatus` | One tracked id; opts show `row=3`, `col=5`, `width=40`, `height=12`, `zindex=50`. |
| T1.4 | `:ProbeShow 3 5`, then `:ProbeMove 10 20` | Image moves to row 10, column 20 with no visible flicker and no duplicate image. |
| T1.5 | `:ProbeShow 3 5`, then `:ProbeDestroy`, `:ProbeStatus`, `:ProbeDestroy` | Image disappears; tracker is empty. Second `:ProbeDestroy` — no error. |

## Tier 2 — layout

| Case | Commands | Expected check |
|---|---|---|
| T2.1 | Put cursor on line 6, run `:ProbeShowAt`, then `:ProbeSync` | Image top-left aligns with the first line of the first fenced block. `:ProbeShow` is a fixed-position test and will not follow the buffer. |
| T2.2 | `:ProbeShowAt`, `:ProbeSync`, then `gg` / `G` / `Ctrl-D` / `Ctrl-U` | Image follows its source line, disappears cleanly when the line scrolls off-screen, and reappears on scroll-back. No bottom-row ghost. |
| T2.2b | `:ProbeShowAt`, `:ProbeSync`, then insert lines above the diagram from line 2 | Image follows the diagram via its extmark anchor, not the original line number. |
| T2.3 | `:ProbeShowAt`, `:ProbeSync`, `:vsplit`, then `:ProbeShowAt` in the new window | Each window shows its own image at its own source line; neither image appears in the other window's region. |
| T2.4 | Set up two windows as in T2.3, then drag-resize or `:vertical resize 60` | Images stay aligned with their source lines; no detached duplicates. |
| T2.5 | `:ProbeShowAt`, `:ProbeSync`, then resize the terminal window | Image stays aligned; no flicker that moves the cursor. |

## Tier 3 — concealment, replacement, cleanup

| Case | Commands | Expected check |
|---|---|---|
| T3.1 | Put cursor inside the first fenced block, run `:ProbeConceal`, then move the cursor outside the block | The notification must report rows 4-8 (0-indexed) for the fresh demo buffer. Mermaid source is hidden while surrounding Markdown stays visible; moving back into the block reveals the cursor line. Buffer contents are unchanged. |
| T3.2 | `:ProbeShowAt`, `:ProbeSync`, then `:ProbeVirtLines 12` | Twelve blank virtual lines appear after the cursor line; following text moves down; image does not overlap text. |
| T3.3 | `:ProbeShowAt`, `:ProbeSync`, then `:ProbeReplace` | The 8×4 fixture replaces the 48×24 fixture at the same source line. No second image is left behind. |
| T3.4 | `:ProbeShowAt`, `:ProbeSync`, `:ProbeDestroyAll`, then `:qa!` | All images disappear before exit; no image survives Neovim exit. |
| T3.5 | `:ProbeShowAt`, `:ProbeSync`, `:vsplit`, `:ProbeShowAt`, `:ProbeWinDiag`, `:q`, then `:ProbeStatus` | No orphaned placement remains in the closed window. Attach `/tmp/mermaid-phase0-windows.txt` if a placement is misplaced. |

## Triage

| Symptom | Likely cause | Next step |
|---|---|---|
| No image, `:ProbeSupport` false | No `stdout_tty`, unsupported terminal, Apple Terminal, tmux passthrough disabled | Record environment; retry outside tmux or enable `allow-passthrough on` |
| Image appears at wrong cell | Coordinate mapping wrong for tabline/winbar/wrap/fold | Capture `:ProbeCapture` + `:ProbeDump` output and note actual vs expected row/col |
| Image at correct row but column 0 | Ghostty clamps placements wider than the terminal (`col + width = 45` for T1.2) | Check `:echo &columns` (need ≥45) and `/tmp/mermaid-phase0-placement.txt` (`col = 5`? `\27[3;5H`?); widen the window and retry |
| Image moved to the far right edge after `:vsplit` | `screen_position()` double-counted the window offset by adding `nvim_win_get_position()` to `screenpos()` (fixed 2026-12-22) | Run `:ProbeWinDiag` while the split is open and attach `/tmp/mermaid-phase0-windows.txt`; if `screen` exceeds `columns`, the coordinate mapping regressed |
| Image detaches on scroll | Re-place not triggered or terminal scrolling semantics differ | Note `WinScrolled` behaviour and whether re-place fixes it |
| Duplicate images | Placement id reuse or soft delete leftovers | Record sequence of `:ProbeReplace` / `:ProbeDestroy` |
| Flicker on update | Terminal redraw, not API update path | Note whether cursor jumped |
| Image overlaps text | Virtual-line height insufficient | Record image height in cells and required virtual lines |

## Handoff

When finished, send back `docs/phase0-results.jsonl` plus a short summary separating real failures from environment skips.
