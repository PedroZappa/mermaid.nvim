# Phase 0 manual verification procedure

Opt-in only. This is not part of `make check` and never runs in CI. It exists because mocked and headless tests cannot validate image placement.

Operator results so far are recorded in `phase0-results.jsonl`. Tier 1 basic display and Tier 2 layout cases passed in direct Ghostty. Complete Tier 3 to finish Phase 0 sign-off.

## Wizard

An optional wizard drives these cases, prints each case before and after launching Neovim, and appends the same JSONL verdicts described below. It is never part of `make check` or CI.

```sh
make wizard                                  # interactive, launches Neovim per case
python3 scripts/phase0_wizard.py --list      # list the 16 cases
python3 scripts/phase0_wizard.py --run --tier stress
python3 scripts/phase0_wizard.py --run --only T3.1,T3.2
python3 scripts/phase0_wizard.py --run --resume
python3 scripts/phase0_wizard.py --run --no-launch   # operator already has Neovim open
python3 scripts/phase0_wizard.py --run --results /tmp/results.jsonl
```

Flags: `--run`, `--list`, `--only`, `--tier`, `--resume`, `--no-launch`, `--results`, `-h/--help`. The machine-readable catalog lives in `prototypes/phase0/catalog.py`; `make test-wizard` checks its structure without launching anything. Output is colored on a TTY; set `NO_COLOR=1` for plain output or `FORCE_COLOR=1` to force colors in a pipe.

## Known environment blocker

Operator runs inside tmux returned `:ProbeSupport` = false and no image, with `raw_apc_response=NO_RESPONSE`: tmux consumed the graphics query. Outside tmux, Ghostty answered but with `EINVAL: invalid data` because Neovim 0.13's capability query has no payload. This EINVAL does not block real image transmission. Before running the tiered cases, confirm `TERM_PROGRAM` is not `tmux` and `TMUX` is empty, then run `:ProbeShow 3 5` and verify visually that an image appears. Ignore the EINVAL warning from `:ProbeSupport`.

## Prerequisites

- Neovim 0.13+ with `vim.ui.img`.
- A graphics-capable terminal: Kitty, Ghostty, WezTerm, Konsole, iTerm2 or Warp.
- Inside tmux: tmux 3.3+ with `allow-passthrough on` is required, but passthrough behaviour must still be tested.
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

## Tier 1 — baseline

| Case | Commands | Expected check |
|---|---|---|
| T1.1 | `:ProbeSupport` | Reports `true`. If `false`, skip the remaining cases and note the terminal/multiplexer. |
| T1.2 | `:ProbeShow 3 5` | A four-quadrant PNG with a white crosshair appears at screen row 3, column 5, scaled to 40×12 cells. |
| T1.3 | `:ProbeStatus` | One tracked id; opts show `row=3`, `col=5`, `width=40`, `height=12`, `zindex=50`. |
| T1.4 | `:ProbeMove 10 20` | Image moves to row 10, column 20 with no visible flicker and no duplicate image. |
| T1.5 | `:ProbeDestroy`, `:ProbeStatus` | Image disappears; tracker is empty. Repeat `:ProbeDestroy` — no error. |

## Tier 2 — layout

| Case | Commands | Expected check |
|---|---|---|
| T2.1 | Put cursor on line 6, run `:ProbeShowAt`, then `:ProbeSync` | Image top-left aligns with the first line of the first fenced block. `:ProbeShow` is a fixed-position test and will not follow the buffer. |
| T2.2 | `:ProbeSync`, then `gg` / `G` / `Ctrl-D` / `Ctrl-U` | Image follows its source line, disappears cleanly when the line scrolls off-screen, and reappears on scroll-back. No bottom-row ghost. |
| T2.2b | Insert lines above the diagram while `:ProbeSync` is active | Image follows the diagram via its extmark anchor, not the original line number. |
| T2.3 | While image visible: `:vsplit`, then `:ProbeShowAt` in the new window | Each window shows its own image at its own source line; neither image appears in the other window's region. |
| T2.4 | Drag-resize or `:vertical resize 60` in a split | Images stay aligned with their source lines; no detached duplicates. |
| T2.5 | `:only`, then resize the terminal window | Image stays aligned; no flicker that moves the cursor. |

## Tier 3 — concealment, replacement, cleanup

| Case | Commands | Expected check |
|---|---|---|
| T3.1 | Put cursor inside the first fenced block, run `:ProbeConceal`, then move the cursor outside the block | The notification must report rows 4-8 (0-indexed) for the fresh demo buffer. Mermaid source is hidden while surrounding Markdown stays visible; moving back into the block reveals the cursor line. Buffer contents are unchanged. |
| T3.2 | `:ProbeVirtLines 6` | Six blank virtual lines appear after the cursor line; following text moves down; image does not overlap text. |
| T3.3 | `:ProbeShowAt`, then `:ProbeReplace` | The 8×4 fixture replaces the 48×24 fixture at the same source line. No second image is left behind. |
| T3.4 | `:ProbeDestroyAll`, then `:qa!` | All images disappear before exit; no image survives Neovim exit. |
| T3.5 | `:ProbeShowAt`, close the window with `:q`, then `:ProbeStatus` in another window | No orphaned placement remains in the closed window. |

## Triage

| Symptom | Likely cause | Next step |
|---|---|---|
| No image, `:ProbeSupport` false | No `stdout_tty`, unsupported terminal, Apple Terminal, tmux passthrough disabled | Record environment; retry outside tmux or enable `allow-passthrough on` |
| Image appears at wrong cell | Coordinate mapping wrong for tabline/winbar/wrap/fold | Capture `:ProbeCapture` + `:ProbeDump` output and note actual vs expected row/col |
| Image detaches on scroll | Re-place not triggered or terminal scrolling semantics differ | Note `WinScrolled` behaviour and whether re-place fixes it |
| Duplicate images | Placement id reuse or soft delete leftovers | Record sequence of `:ProbeReplace` / `:ProbeDestroy` |
| Flicker on update | Terminal redraw, not API update path | Note whether cursor jumped |
| Image overlaps text | Virtual-line height insufficient | Record image height in cells and required virtual lines |

## Handoff

When finished, send back `docs/phase0-results.jsonl` plus a short summary separating real failures from environment skips.
