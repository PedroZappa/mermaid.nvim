# Phase 0 investigation — `vim.ui.img` inline layout

**Status:** Complete — all 16 Phase 0 wizard cases passed by the operator in direct Ghostty on 2026-12-22 (`docs/phase0-results.jsonl`), covering placement, scroll, off-screen hide/recreate, extmark anchoring, splits, resize, concealment, virtual lines, replacement and cleanup. Phase 0 signed off.
**Date:** 2026-12-21
**Environment:** Neovim 0.13.0 (`/opt/homebrew/Cellar/neovim/0.13.0`), Ghostty via tmux 3.8a (`allow-passthrough on`), LuaJIT 2.1.
**Prototype:** `prototypes/phase0/`
**Evidence labels:** `[SRC]` read from installed source/spec · `[TEST]` headless test with captured UI output · `[REASON]` derived from API semantics · `[UNVERIFIED]` requires a real graphics-capable terminal.

---

## 1. Summary

`vim.ui.img` can display a PNG, reposition it without retransmitting bytes, and delete it. It has **no concept of buffers or windows**: every placement is an absolute terminal cell coordinate. Inline behaviour must therefore be produced by a display adapter that maps buffer positions to screen cells and re-places images on scroll, resize and window changes.

No blocking API limitation was found. Direct-Ghostty visual checks all passed (16/16), and all 11 tmux passthrough assessment cases passed inside tmux with `allow-passthrough on` (`docs/phase0-tmux-results.jsonl`, `docs/phase0_tmux_MANUAL.md`).

---

## 2. Installed API surface

From `share/nvim/runtime/lua/vim/ui/img.lua` and `.../img/_kitty.lua` `[SRC]`:

| Function | Verified behaviour |
|---|---|
| `set(bytes, opts)` | Transmits PNG bytes and creates a placement. `opts`: `row`, `col` (1-indexed), `width`, `height` (cells), `zindex`. Returns a placement id. `[SRC][TEST]` |
| `set(id, opts)` | Reuses the stored image and placement ids, sends only a new placement command. Other opts are preserved by a forced merge. This is the flicker-free reposition path. `[SRC][TEST]` |
| `get(id)` | Returns a deep copy of the Lua-side opts table. It does **not** query the terminal. `[SRC][TEST]` |
| `del(id)` | Deletes the image/placements and removes the Lua state entry. Returns `false` for unknown ids. `[SRC][TEST]` |
| `del(math.huge)` | Deletes **all** images known to the terminal and clears Lua state. `[SRC][TEST]` |
| `_supported(opts)` | Private, blocking capability probe. Requires a UI with `stdout_tty`, rejects `Apple_Terminal`, sends a Kitty APC query. `[SRC]` |
| `VimLeavePre` | Automatically calls `del(math.huge)`. `[SRC]` |

`row`/`col` are terminal screen cells, not buffer coordinates. `[SRC]`

### Raw protocol emitted `[TEST]`

Captured with `img_probe.capture_start()`, which wraps `nvim_ui_send()` while preserving pass-through:

1. Transmission: `ESC_G t=d,f=100,a=t,i=<img_id>,q=2,m=<0|1>;<base64> ESC\`, base64 chunked at 4096 characters.
2. Placement: `ESC7 ESC[?25l ESC[<row>;<col>H ESC_G a=p,i=<img_id>,p=<placement_id>,C=1,q=2,c=<width>,r=<height>,z=<zindex> ESC\ ESC8 ESC[?25h`.
3. Update: placement command only (no transmission).
4. Delete: `ESC_G a=d,d=i,i=<img_id>,q=2 ESC\`.
5. Delete all: `ESC_G a=d,d=A,q=2 ESC\`.

The cursor is saved, moved to the absolute cell, the image is placed with `C=1` (no cursor movement), and the cursor is restored. `[SRC][TEST]`

---

## 3. Kitty protocol facts relevant to layout

From the official graphics protocol specification `[SRC]`:

- Placements are anchored to the screen cell occupied by the cursor when the placement command is received.
- `c`/`r` scale the image into a cell rectangle; when both are set, the image is letterboxed to preserve aspect ratio.
- Negative `z` draws under text; non-negative draws over it.
- Reusing the same `(image id, placement id)` replaces the old placement without flicker — this is exactly what `set(id, opts)` does.
- Images must scroll with the text when the terminal scrolls. **This does not mean they follow a buffer line**: Neovim may redraw rows instead of scrolling the terminal, so a screen-anchored image can detach from its source line. Anchoring must be recomputed explicitly.
- The protocol provides Unicode placeholders (`U=1`) and relative placements (`P`/`Q`) designed for host applications and multiplexers. `vim.ui.img` exposes neither; using them would require bypassing the module.
- `d=i` (lowercase) removes placements without necessarily freeing stored pixel data; `d=A` frees data but removes every image in the terminal. `vim.ui.img` exposes only these two delete forms.

---

## 4. Coordinate mapping

`vim.fn.screenpos(win, lnum, col)` already returns **absolute**, 1-indexed terminal screen cells, including the window's position in splits; it returns zeroes when the position is not visible. Adding `nvim_win_get_position(win)` double-counts the window offset and pushed placements past the right edge of the terminal in vertical splits (the T3.5 failure). The correct mapping is:

```lua
local sp = vim.fn.screenpos(win, lnum, col)
local screen_row, screen_col = sp.row, sp.col
```

Verified in a real headless `:vsplit` (80 columns, left window at `{0, 41}`: `screenpos()` = `(6, 46)`, not `(6, 87)`) and asserted by regression checks in `tests/headless_api_test.lua` `[TEST]`. Caveats `[UNVERIFIED]`:

- `screenpos()` ignores concealment and does not account for virtual-line offsets in headless mode.
- Wrapped lines, folds, tabline and winbar offsets need confirmation in a real window.
- Off-screen lines return `row = 0`. The first prototype parked placements at `lines + 1`; visually this was clamped to the bottom row, so the image "glitched to the bottom". The current prototype deletes the placement instead and recreates it from cached bytes when the line is visible again.

---

## 5. Experiment results

| Experiment | Result | Evidence |
|---|---|---|
| Display PNG via `set()` | Emits valid transmit + placement; visually confirmed: four-quadrant PNG renders at row 3, column 5 in a ≥45-column Ghostty window. T1.2 initially failed at column 0 in a narrow window while Neovim emitted `\027[3;5H` and `opts.col=5`; see §6 item 12 | `[SRC][TEST][VISUAL]` |
| `get()` / `del()` | Copy semantics and delete commands confirmed | `[TEST]` |
| Positioning relative to buffer | Not native; screen-relative only. Adapter mapping implemented | `[SRC][TEST][REASON]` |
| Scroll alignment | A fixed `:ProbeShow` placement stays at its screen cell, as designed. An anchored placement now follows its source line, disappears cleanly off-screen and reappears on scroll-back. The earlier bottom-row glitch was caused by parking at row `lines + 1`; it is fixed by deletion and recreation | `[VISUAL]` operator-reported |
| Window resize | Resizing keeps images aligned | `[VISUAL]` operator-reported |
| Splits / two windows on one buffer | T2.3/T2.4 passed (two windows, independent images, resize aligned); T3.5 failed twice on 2026-12-22 when `:ProbeSync` was active during `:vsplit` — the image moved to the far right terminal edge. Root cause: `screen_position()` added `nvim_win_get_position()` to `screenpos()`, double-counting the window offset. Fixed and regression-tested | `[VISUAL][TEST]` |
| Concealment | `conceal=''` extmark created and removed without editing buffer lines | `[TEST]` for extmarks, `[UNVERIFIED]` visually |
| Virtual-line layout | `virt_lines` extmark created/removed; buffer unchanged | `[TEST]` for extmarks, `[UNVERIFIED]` visually |
| Replacement / cleanup | Reposition is flicker-free; byte replacement needs delete + new `set`; `VimLeavePre` deletes all | `[SRC][TEST]` |

Headless checks: **69 passed, 0 failed** (`make test`). Typechecking: **no diagnostics** (`make typecheck`).

---

## 6. Limitations and risks

1. **Visual confirmation is operator-supplied, not agent-executed.** The agent shell has no TTY. The operator confirmed in direct Ghostty that fixed PNG rendering, anchored scroll, off-screen hide/recreate, extmark anchoring, splits and resize all behave correctly. Tier 3 concealment, virtual-line, replacement and cleanup checks remain visually unverified.
2. **tmux requires DCS passthrough wrapping (verified blocker 2026-12-21; transport added and all 11 tmux cases passed 2026-12-22).** An interactive run inside tmux reported `:ProbeSupport` = false and no image; `:ProbeDiag` showed `TERM_PROGRAM=tmux`, `TMUX` set, `stdout_tty=true`, `raw_apc_response=NO_RESPONSE`. `allow-passthrough on` alone is insufficient because `vim.ui.img` emits raw APC/CSI sequences. `prototypes/phase0/tmux_passthrough.lua` now wraps `nvim_ui_send` sends containing `\027_G` in `ESC P tmux; <ESC-doubled payload> ESC \` (including `VimLeavePre` delete-all), adds the pane offset (`-t $TMUX_PANE`, `#{pane_left}` / `#{pane_top}` plus a `pane-border-status=top` shift) to `screenpos()`, and treats passthrough enablement as the capability signal because tmux 3.8a swallows/mangles APC replies — matching `../STRUDEL/strdl-nvim/lua/strdl/visual/native_img.lua`. Deterministic checks verify framing, gating, offsets and capability handling. Inside tmux, all 11 assessment cases passed visually (fixed placement, DCS framing, anchored scroll, splits, pane offsets, concealment, virtual lines, replacement and cleanup). TM2.1 initially failed with the image at the top of the buffer, then passed after anchor diagnostics and a fresh session; the exact cause of the transient failure was not isolated. `[SRC][TEST][VISUAL]`
3. **Direct Ghostty answers, but rejects Neovim's query (verified 2026-12-21).** Outside tmux, `:ProbeDiag` reported `TERM_PROGRAM=ghostty`, `TMUX=nil`, `stdout_tty=true`, `supported=true`, `msg="EINVAL: invalid data"`, `raw_apc_response="\27_Gi=4242;EINVAL: invalid data"`. Ghostty 1.4.0 therefore implements the protocol; it rejects Neovim 0.13's capability query because that query sends no payload while defaulting to RGBA (`f=32`). The Kitty spec's own query example uses `s=1,v=1,f=24,t=d` with the 4-character payload `AAAA`. This is a Neovim/Ghostty compatibility quirk, not absence of graphics support, and it does not affect real PNG transmission. `vim.ui.img._supported()` returning `true` with a non-nil error message must not be treated as a clean capability result.
4. **Delete granularity.** Only `d=i` (soft, keeps data) and `d=A` (deletes every terminal image) are exposed. Repeated render/edit cycles may leave terminal-side pixel data until quota eviction. `[SRC]`
5. **No window/buffer identity in the API.** Cleanup on `WinClosed`, `BufWipeout` and buffer reload is entirely the plugin's responsibility.
6. **Virtual lines vs. image height.** `r` is in cells, but virtual lines must be sized to reserve space without pushing text incorrectly. Needs visual measurement.
7. **Off-screen placements cannot be hidden by moving them.** Off-screen coordinates are clamped to the terminal screen, so a placement parked at row `lines + 1` appears on the bottom row. The only reliable hide with this API is deletion, followed by retransmission when the line is visible again. `[VISUAL][TEST]`
8. **Plain line numbers are unstable anchors.** Inserting lines above a diagram changes its line number; a stable extmark must be resolved on every sync. `[TEST]`
9. **Experimental API.** `vim.ui.img` and `_supported()` are explicitly unstable; the adapter must isolate them. `[SRC]`
10. **Terminal coverage.** The spec names Kitty-compatible terminals (Ghostty, WezTerm, Konsole, iTerm2, Warp). Capability queries and visual output differ; each must be tested separately.
11. **Image bytes over the UI channel.** Direct transmission base64-encodes the whole PNG in 4 KiB chunks; large diagrams have measurable transmission cost. Cache/reuse matters. `[SRC]`
12. **Narrow-window column clamping in Ghostty (resolved in wide windows, 2026-12-22).** T1.2 (`:ProbeShow 3 5`, `width=40`, `height=12`, `zindex=50`) failed twice with the PNG at row 3 but column 0; it then passed in a 210-column Ghostty window (`columns=210 lines=51`). `/tmp/mermaid-phase0-placement.txt` from the passing run confirms `requested row=3 col=5`, `opts.col=5` and `\027[3;5H` emitted. Neovim's coordinates are correct; the failures are consistent with Ghostty clamping a placement whose `col + width = 45` exceeds a narrow terminal. The exact failing width was not recorded, so the clamp threshold remains `[UNVERIFIED]`; T1.2 requires a terminal at least 45 columns wide. `[VISUAL][TEST]`
13. **Split-window coordinate double-count (fixed, 2026-12-22).** T3.5 failed twice: after `:vsplit`, the image moved to the far right terminal edge. `screen_position()` added `nvim_win_get_position()` to `screenpos()`, but `screenpos()` already returns absolute screen cells; on an 80-column terminal with the left window at col 41, `screenpos().col = 46` became `87`. Fixed by returning `sp.row, sp.col` directly; two regression checks cover real split geometry and T3.5 passed visually. `[VISUAL][TEST]`

---

## 7. Recommended inline layout strategy

1. **One display adapter** owns every `vim.ui.img` call, id and terminal capability check. No other module touches the API.
2. **One shared image per diagram, one placement per window** that displays it. Store `{buf, win, anchor_extmark, placement_id, image_bytes/source_hash}` per placement. Key state by a local diagram token, not by the placement id, because placements are deleted and recreated.
3. **Anchor at the fence start row with an extmark.** Resolve the extmark to its current buffer line on every sync, then map `(win, lnum, col)` to absolute screen cells with `screenpos()` alone (it already includes the window offset).
4. **Reserve space with extmarks.** Conceal source lines with `conceal=''`; add `virt_lines` to reserve the remaining image height. Never edit the Markdown buffer.
5. **Synchronize on events.** Re-place on `WinScrolled`, `WinResized`, `VimResized`, `CursorMoved*`, `TabEnter`; clean up on `WinClosed`, `BufWipeout`. Coalesce via `vim.schedule()` and skip unchanged coordinates.
6. **Use `set(id, opts)` for moves** so bytes are transmitted once. When the source line is off-screen, **delete** the placement; recreating it from cached bytes on re-entry is required because moving it off-screen only clamps it to the bottom row.
7. **Cursor-aware transitions.** On entering a block: remove placement, remove conceal and virtual lines. On leaving: re-add layout and re-place the last successful image.
8. **Graceful degradation.** Treat a capability reply with a non-nil error message as inconclusive, and a missing reply as unsupported. Notify the user; do not substitute a backend silently.
9. **Cache by content + renderer config** so edits that do not change a diagram never retransmit bytes.

This strategy was validated by all 16 Phase 0 wizard cases in direct Ghostty (`docs/phase0-results.jsonl`).

---

## 8. Unresolved questions for the operator

- ~~Does a PNG render?~~ Yes, in direct Ghostty and inside tmux with DCS passthrough (TM1.2 passed); no with bare `vim.ui.img` sequences through tmux.
- ~~Does the anchored image follow its source line under scroll?~~ Yes.
- ~~Does it disappear cleanly off-screen and reappear on scroll-back?~~ Yes.
- ~~Does resizing a window detach or misplace the image?~~ No.
- ~~Do two windows get independent, correctly positioned images?~~ Yes.
- ~~Do `virt_lines` reserve enough space, and does concealment hide source cleanly at `conceallevel=2`?~~ Yes (T3.1, T3.2 passed).
- ~~Does byte replacement and window/buffer cleanup leave no orphaned placements?~~ Yes (T3.3, T3.4, T3.5 passed).
- Does soft deletion (`d=i`) accumulate terminal-side image data over many edits? **Still open** — not directly measured; terminal quota eviction governs long-run growth.
- Do cursor-aware transitions flicker or move the cursor? **Still open** — not exercised by the Phase 0 prototype (belongs to Phase 2).

The validated cases are recorded in `docs/phase0_MANUAL.md` and `docs/phase0-results.jsonl`.
