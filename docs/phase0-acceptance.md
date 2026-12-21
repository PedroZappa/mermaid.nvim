# Phase 0 acceptance report

**Milestone:** Phase 0 — API and layout feasibility
**Date:** 2026-12-21
**Decision:** **Core exit criterion met — reliable inline placement demonstrated in direct Ghostty. Tier 3 visual checks (concealment, virtual lines, replacement, cleanup) remain before full Phase 0 sign-off.**

---

## 1. Exit criterion

`SPEC.md` §14 defines the Phase 0 exit criterion as:

> demonstrate reliable inline placement or explicitly document the blocking limitation.

Result:

- **Blocking API limitation:** none found. The API can transmit, place, reposition without retransmission, delete and detect terminal support.
- **Reliable inline placement demonstrated:** yes, by operator report in direct Ghostty. An anchored image follows its source line, disappears cleanly off-screen and reappears on scroll-back, follows an extmark when lines are inserted above, and stays aligned across splits and resize. Fixed PNG rendering was also confirmed. Recorded in `docs/phase0-results.jsonl`.
- tmux blocks the protocol and Ghostty rejects Neovim's empty-payload capability query with `EINVAL`; neither prevents real image transmission outside tmux.

The SPEC §14 exit criterion is therefore met. The remaining work is the Tier 3 visual checks required by the mandatory investigation list, not a feasibility blocker.

---

## 2. Deliverables

| Deliverable | Location | Status |
|---|---|---|
| Minimal reproducible prototype | `prototypes/phase0/img_probe.lua`, `minimal_init.lua`, `png_fixture.py` | Complete |
| Deterministic API test suite | `prototypes/phase0/tests/headless_api_test.lua` | Complete, 42/42 passing |
| Typecheck gate | `scripts/typecheck.sh`, `Makefile` | Complete, no diagnostics |
| Engineering investigation report | `docs/phase0-investigation.md` | Complete |
| Recommended layout strategy | `docs/phase0-investigation.md` §7 | Complete |
| Manual verification procedure | `docs/phase0_MANUAL.md` | Complete |
| Verified limitations / open questions | `docs/phase0-investigation.md` §6 and §8 | Complete |

No plugin modules were created under `lua/`. No Mermaid CLI integration was implemented. No dependencies were installed except the approved `lua-language-server` typechecker.

---

## 3. Verification actually performed

Commands run from the repository root:

- `make test` — generated PNG fixtures and ran all 42 headless checks. All passed.
  - Verified: API shape, emitted escape sequences, opts copy semantics, in-place repositioning, deletion commands, id validation, coordinate arithmetic with stubbed `screenpos()`, extmark concealment and virtual lines without buffer modification.
- `make typecheck` — `lua-language-server --check` against Neovim 0.13 LuaCATS metadata. No problems found.
- `file` / `sips` on generated PNG fixtures — valid 48×24 and 8×4 PNGs.

Not performed:

- No image was visually rendered. The shell has no TTY and `nvim_list_uis()` contains no UI with `stdout_tty`, so `vim.ui.img._supported()` returned `false` in every agent-run process.
- No scrolling, resizing, split or multi-window visual test was executed.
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

1. ~~Anchored scroll, off-screen hide/recreate, extmark tracking, splits and resize~~ — operator-confirmed pass.
2. Run Tier 3 in `docs/phase0_MANUAL.md`: concealment, virtual-line spacing, byte replacement and window/buffer cleanup.
3. Record verdicts in `docs/phase0-results.jsonl`.
4. Then Phase 1 may start, with a documented "outside tmux only" limitation and a non-blocking `EINVAL` quirk in Neovim's capability query.
3. If no image appears directly in Ghostty, `vim.ui.img` is not viable on this machine. Do not start Phase 1. Choose between Kitty Unicode placeholders via the display adapter (text-based, works through tmux), a documented outside-tmux-only requirement, or stopping. Options that change the presentation architecture require explicit approval.

---

## 6. Known limitations of this report

- The recommended layout strategy is derived from source and protocol semantics, not from observed visual output.
- The environment's terminal is Ghostty behind tmux; results on Kitty, WezTerm, Konsole, iTerm2 or Warp are unknown.
- `vim.ui.img` is experimental and may change in later Neovim versions; the adapter boundary is the mitigation.
