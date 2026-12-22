# Phase 0 acceptance report

**Milestone:** Phase 0 — API and layout feasibility
**Date:** 2026-12-21
**Decision:** **Phase 0 complete — all 16 wizard cases passed by the operator in direct Ghostty on 2026-12-22 (`docs/phase0-results.jsonl`). Reliable inline placement, scroll, resize, splits, concealment, virtual lines, replacement and cleanup are demonstrated.**

---

## 1. Exit criterion

`SPEC.md` §14 defines the Phase 0 exit criterion as:

> demonstrate reliable inline placement or explicitly document the blocking limitation.

Result:

- **Blocking API limitation:** none found. The API can transmit, place, reposition without retransmission, delete and detect terminal support.
- **Reliable inline placement demonstrated:** yes, by operator report in direct Ghostty. An anchored image follows its source line, disappears cleanly off-screen and reappears on scroll-back, follows an extmark when lines are inserted above, and stays aligned across splits and resize. Fixed PNG rendering was also confirmed. Recorded in `docs/phase0-results.jsonl`.
- Bare `vim.ui.img` sequences are blocked by tmux, and Ghostty rejects Neovim's empty-payload capability query with `EINVAL`; the DCS passthrough transport resolves fixed placements inside tmux (TM1.1–TM1.4 passed), while anchored tmux cases remain under assessment.

The SPEC §14 exit criterion is therefore met. The remaining work is the Tier 3 visual checks required by the mandatory investigation list, not a feasibility blocker.

---

## 2. Deliverables

| Deliverable | Location | Status |
|---|---|---|
| Minimal reproducible prototype | `prototypes/phase0/img_probe.lua`, `minimal_init.lua`, `png_fixture.py` | Complete |
| Deterministic API test suite | `prototypes/phase0/tests/headless_api_test.lua` | Complete, 69/69 passing |
| Typecheck gate | `scripts/typecheck.sh`, `Makefile` | Complete, no diagnostics |
| Engineering investigation report | `docs/phase0-investigation.md` | Complete |
| Recommended layout strategy | `docs/phase0-investigation.md` §7 | Complete |
| Manual verification procedure | `docs/phase0_MANUAL.md` | Complete |
| Verified limitations / open questions | `docs/phase0-investigation.md` §6 and §8 | Complete |

No plugin modules were created under `lua/`. No Mermaid CLI integration was implemented. No dependencies were installed except the approved `lua-language-server` typechecker.

---

## 3. Verification actually performed

Commands run from the repository root:

- `make test` — generated PNG fixtures and ran all 69 headless checks. All passed.
  - Verified: API shape, emitted escape sequences, opts copy semantics, in-place repositioning, deletion commands, id validation, coordinate arithmetic with stubbed `screenpos()`, extmark concealment and virtual lines without buffer modification.
- `make typecheck` — `lua-language-server --check` against Neovim 0.13 LuaCATS metadata. No problems found. `scripts/typecheck.sh` finds `lua-language-server` on `PATH` or in the standard Mason install location, so `make check` enforces it automatically.
- `make format-check` — 8 files within 120 columns.
- `file` / `sips` on generated PNG fixtures — valid 48×24 and 8×4 PNGs.

Not performed by the agent:

- No image was visually rendered by the agent shell: it has no TTY and `nvim_list_uis()` contains no UI with `stdout_tty`, so `vim.ui.img._supported()` returned `false` in every agent-run process. Visual confirmation came from the operator in direct Ghostty (see §1 and `docs/phase0-results.jsonl`).
- All visual checks were performed by the operator; the agent shell has no graphics-capable UI. Final verdicts for all 16 cases are recorded in `docs/phase0-results.jsonl`.
- No Mermaid CLI rendering test was executed.

---

## 4. Findings affecting later phases

1. Image positions are absolute screen cells. Every scroll/resize/window change requires an explicit re-place via `set(id, opts)`.
2. One placement per diagram per window is required; the API cannot track buffers or windows.
3. Vertical space must be reserved with virtual lines; concealment alone leaves the source rows occupied.
4. Byte replacement is delete + create; repositioning is not.
5. Cleanup on window/buffer close is plugin responsibility; the API only cleans up on `VimLeavePre`.
6. Terminal support detection requires a real UI with `stdout_tty`; headless tests cannot validate capability.

---

## 5. Required before Phase 1

1. ~~Anchored scroll, off-screen hide/recreate, extmark tracking, splits and resize~~ — operator-confirmed pass (a split coordinate double-count was found and fixed before T3.5 passed).
2. ~~Run all Tier 1/Tier 2/Tier 3 cases in `docs/phase0_MANUAL.md`~~ — all 16 cases passed.
3. ~~Record verdicts in `docs/phase0-results.jsonl`~~ — recorded; every case has a latest `pass` verdict.
4. Phase 1 may start, with the documented non-blocking `EINVAL` quirk in Neovim's capability query, the ≥45-column requirement for T1.2's 40-cell fixture, and the tmux DCS passthrough anchored-case assessment tracked in `docs/phase0_tmux_MANUAL.md`.

---

## 6. Known limitations of this report

- The recommended layout strategy was derived from source and protocol semantics and is now visually validated on direct Ghostty; results on Kitty, WezTerm, Konsole, iTerm2 or Warp are unknown.
- The 16 native wizard cases passed outside tmux in Ghostty; inside tmux, DCS passthrough baseline cases TM1.1–TM1.4 passed while anchored cases are still under assessment (`docs/phase0-tmux-results.jsonl`).
- `vim.ui.img` is experimental and may change in later Neovim versions; the adapter boundary is the mitigation.
