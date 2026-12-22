# Phase 0 prototype — `vim.ui.img`

Self-contained investigation harness. It is not plugin code and must not be imported by `lua/mermaid/`.

## Layout

| File | Purpose |
|---|---|
| `img_probe.lua` | The only module that calls `vim.ui.img`. Capability probe, image lifecycle, coordinate mapping, sync handlers, conceal/virt-line helpers and a UI-output capture helper. Every public function has LuaCATS annotations. |
| `tmux_passthrough.lua` | Transport adapter that wraps `nvim_ui_send` in tmux DCS passthrough when available, probes graphics support through the wrapper and computes pane origin offsets. |
| `minimal_init.lua` | Interactive Neovim init file. Creates an unsaved Markdown buffer, appends wizard case steps when `MERMAID_PHASE0_CASE_FILE` is set, and registers `:Probe*` commands. |
| `png_fixture.py` | Standard-library PNG generator (no dependency install). |
| `fixtures/` | Generated PNGs: 48×24 and 8×4. |
| `tests/headless_api_test.lua` | 69 deterministic checks with `nvim_ui_send` captured, not a visual test. |

## Quick start

```sh
make check                 # fixtures + headless tests + typecheck + width check
make verify                # alias for check; NO_COLOR=1 make verify stays plain
nvim -u prototypes/phase0/minimal_init.lua
```

Then, inside Neovim:

```vim
:ProbeSupport
:ProbeShow 3 5
:ProbeStatus
:ProbeMove 10 20
:ProbeDestroy
```

For the full experiment sequence, follow `docs/phase0_MANUAL.md`.

## Commands

| Command | Purpose |
|---|---|
| `:ProbeSupport` | Query terminal graphics support via the private `_supported()` |
| `:ProbeDiag` | Write terminal/UI/raw APC query diagnostics to `/tmp/mermaid-phase0-diag.txt` |
| `:ProbeShow [row] [col]` | Show the 48×24 fixture at fixed absolute screen cells (rendering test only; does not follow the buffer) |
| `:ProbeShowAt` | Anchor the fixture at the cursor's buffer line (use with `:ProbeSync` for scroll tests) |
| `:ProbeShowSecond` | Add an independent image in the current window |
| `:ProbeMove [row] [col]` | Reposition the primary image via `set(id, opts)` |
| `:ProbeReplace` | Delete and recreate the primary image with the 8×4 fixture |
| `:ProbeDestroy` / `:ProbeDestroyAll` | Delete one image / all images |
| `:ProbeSync` | Toggle scroll, resize and window lifecycle handlers |
| `:ProbeConceal` | Detect the Mermaid fence at the cursor and conceal exactly that block with an extmark |
| `:ProbeVirtLines [count]` | Reserve vertical space with `virt_lines` |
| `:ProbeCapture` / `:ProbeCaptureStop` / `:ProbeDump` | Record actual sent escape sequences (post-tmux wrapping); `:ProbeDump` writes `/tmp/mermaid-phase0-capture.txt` without switching buffers |
| `:ProbeTmuxDiag` | Write tmux passthrough state, pane offsets and capability probe result to `/tmp/mermaid-phase0-tmux.txt` |

## Typechecking

`make typecheck` runs `lua-language-server --check` with the installed Neovim runtime's LuaCATS metadata injected dynamically by `scripts/typecheck.sh`. It finds `lua-language-server` on `PATH` or in the standard Mason install directory, and is enforced by `make check` alongside `make test` and `make format-check`.

## Manual wizards (opt-in)

`make wizards` opens the catalog-driven selector in `scripts/menu.py` (`WIZARD=<id>` for direct launch, `ARGS` for extra arguments); `make wizard` and `make tmux-wizard` are hidden aliases for its two entries. `scripts/phase0_wizard.py` drives the cases in `docs/phase0_MANUAL.md` (pure catalog `prototypes/phase0/catalog.py`, verified by `make test-wizard`).

`scripts/tmux_wizard.py` runs the tmux passthrough assessment (see `docs/phase0_tmux_MANUAL.md`), writing verdicts to `docs/phase0-tmux-results.jsonl` (pure catalog `prototypes/phase0/tmux_catalog.py`, verified by `make test-tmux-wizard`). The menu, its entries, and its integrity check (`make test-menu`) are never part of `make check`, `make verify` or CI.

Wizard colors are enabled on a TTY unless `NO_COLOR` is set, and can be forced with `FORCE_COLOR=1`.

## Important limitation

The headless suite mocks UI output. It proves API semantics and emitted escape sequences; it does **not** prove that a terminal renders the image, that scrolling keeps it aligned, or that virtual lines reserve space. Those require the opt-in manual procedures in `docs/phase0_MANUAL.md` and `docs/phase0_tmux_MANUAL.md`. Native direct-Ghostty cases (16/16) and tmux DCS passthrough assessment cases (11/11) all passed on Ghostty.
