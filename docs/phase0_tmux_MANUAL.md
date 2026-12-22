# Phase 0 tmux passthrough manual verification

Opt-in only. This is not part of `make check`, `make verify` or CI. It exists because mocked and headless tests cannot prove that tmux forwards Kitty graphics to the outer terminal or that pane offsets align.

All 11 cases have recorded passes in `docs/phase0-tmux-results.jsonl` on Ghostty + tmux 3.8a; this procedure remains available for regression checks and other tmux/terminal combinations.

## Wizard

The opt-in wizard drives 11 escalating cases, prints each case before and after launching Neovim, embeds its numbered steps and complete command sequence at the bottom of the demo buffer, and appends JSONL verdicts to `docs/phase0-tmux-results.jsonl` (separate from the native-terminal log).

```sh
make wizards                                       # catalog menu: pick or WIZARD=<id>
make tmux-wizard                                   # hidden alias for WIZARD=tmux-wizard
python3 scripts/tmux_wizard.py --list              # list the 11 cases
python3 scripts/tmux_wizard.py --run --resume      # skip cases already passed
python3 scripts/tmux_wizard.py --run --only TM1.2,TM2.4
python3 scripts/tmux_wizard.py --run --tier stress
python3 scripts/tmux_wizard.py --run --no-launch   # operator already has Neovim open
python3 scripts/tmux_wizard.py --run --results /tmp/tmux-results.jsonl
```

Flags: `--run`, `--list`, `--only`, `--tier`, `--resume`, `--no-launch`, `--results`, `-h/--help`. `--resume` skips only cases whose latest verdict is `pass`, so failures are retried. The pure catalog is `prototypes/phase0/tmux_catalog.py`; `make test-tmux-wizard` checks its structure without launching anything.

Inside each launched Neovim, press `G` to read the case steps and commands, run them in order, then `:q` and record the verdict.

## Prerequisites

- Neovim 0.13+ with `vim.ui.img` inside tmux 3.3+ (`allow-passthrough on` or `all`).
- Outer terminal with Kitty graphics support (Ghostty verified).
- Terminal at least 45 columns wide for the 40-cell fixed fixture (TM1.2, TM2.4).
- Launch: `nvim -u prototypes/phase0/minimal_init.lua`. The prototype auto-installs the DCS passthrough wrapper when `$TMUX`, a `stdout_tty` UI, tmux ≥3.3 and `allow-passthrough` are present.

## Response protocol

Reply with one verdict per case:

- `[p]ass` — observed behaviour matched the check.
- `[f]ail` — observed behaviour did not match. Add a short reason.
- `[s]kip` — environment cannot exercise the case (never for a regression). Add the reason.
- `[n]ote` — observation that does not change pass/fail.
- `[r]elaunch` — restart Neovim with the same init file and repeat the case.
- `[q]uit` — stop; keep already-recorded verdicts.

Each verdict is appended as one JSON line to `docs/phase0-tmux-results.jsonl`:

```json
{"version":1,"timestamp":"2026-12-22T10:00:00Z","case_id":"TM1.2","status":"pass","title":"Fixed PNG renders inside tmux","tier":"baseline"}
```

Add `"note":"..."` for any non-pass verdict.

## Tiers

The tables summarize each check; run the complete command sequence printed by the wizard and embedded in the Neovim buffer.

### Tier 1 — baseline

| Case | Focus | Expected check |
|---|---|---|
| TM1.1 | `:ProbeTmuxDiag` | `installed=true`, `supported=true`, pane offsets match; `NO_RESPONSE` in `raw_apc_response` is expected through tmux 3.8a. |
| TM1.2 | `:ProbeShow 3 5` | PNG at row 3, column 5 inside tmux; `:ProbeStatus` reports `col=5`. |
| TM1.3 | `:ProbeCapture`, `:ProbeShow 3 5`, `:ProbeDump` | `/tmp/mermaid-phase0-capture.txt` shows `\27Ptmux;` framing and doubled ESC bytes; PNG stays at row 3, column 5 and demo buffer stays visible. |
| TM1.4 | `:ProbeDestroy`, `vim.ui.img.del(math.huge)` | No image or stale placement remains. |

### Tier 2 — layout

| Case | Focus | Expected check |
|---|---|---|
| TM2.1 | `:ProbeShowAt`, `:ProbeSync`, `:ProbeWinDiag` | Anchored image aligns with the first Mermaid fence with pane offset applied; attach `/tmp/mermaid-phase0-anchor.txt` if misplaced. |
| TM2.2 | Scroll off-screen and back | Hide/recreate follows the source line; no bottom-row ghost. |
| TM2.3 | `:vsplit`, `:ProbeWinDiag`, `:q` | Two Neovim windows keep independent aligned images; no orphan on close. |
| TM2.4 | `:!tmux split-window -h`, `:ProbeTmuxDiag` | `col_offset` increases; PNG lands inside the Neovim pane, not the sibling pane. |

### Tier 3 — stress

| Case | Focus | Expected check |
|---|---|---|
| TM3.1 | `:ProbeConceal`, `:ProbeVirtLines 12` | Source hidden, 12 virtual rows reserved, buffer unchanged. |
| TM3.2 | `:ProbeReplace` | 8×4 fixture replaces 48×24 with no leftover placement. |
| TM3.3 | `:ProbeDestroyAll`, `:qa!` | No image survives in the outer terminal after exit. |

## Triage

| Symptom | Likely cause | Next step |
|---|---|---|
| `installed=false` | No `stdout_tty`, `$TMUX` unset, tmux <3.3, or `allow-passthrough` off | Check `:ProbeTmuxDiag`, `tmux show-options -gv allow-passthrough`, and run outside headless Neovim |
| No image, but `installed=true` | Outer terminal lacks Kitty graphics, or DCS wrapper not active | Attach `/tmp/mermaid-phase0-tmux.txt` and `/tmp/mermaid-phase0-capture.txt`; confirm Ghostty outside tmux |
| Image shifted right/left | `col_offset` wrong for pane layout | Check `TMUX_PANE`, `#{pane_left}` and `/tmp/mermaid-phase0-tmux.txt`; compare with `strdl-nvim`'s `tmux_offset()` |
| Image at top of buffer after `:ProbeShowAt` | Initial `(1,1)` placement not moved by the anchored update, or wrong computed row (transient failure seen once in TM2.1, resolved after anchor diagnostics and a fresh session) | Restart Neovim, clear stale placements with `:lua vim.ui.img.del(math.huge)`, and attach `/tmp/mermaid-phase0-anchor.txt` and `/tmp/mermaid-phase0-windows.txt` if it recurs |
| Image shifted up/down | `pane-border-status` shift or top status line | Check `pane_top` and `pane-border-status`; `:ProbeTmuxDiag` refreshes offsets |
| Stale image from earlier session | Terminal-side pixels not freed by soft delete | Run `:lua vim.ui.img.del(math.huge)` or restart the tmux pane |

## Handoff

Send back `docs/phase0-tmux-results.jsonl` plus the relevant `/tmp/mermaid-phase0-*.txt` diagnostics, separating real failures from environment skips.
