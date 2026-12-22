# mermaid.nvim

Native inline Mermaid diagrams for Markdown buffers in Neovim 0.13+, using the
built-in `vim.ui.img` API and the official Mermaid CLI (`mmdc`). The original
Markdown document is never modified by rendering.

## Status

Phase 0 (API and layout feasibility) is complete: all 16 direct-Ghostty cases
and all 11 tmux DCS passthrough cases passed (`docs/phase0-results.jsonl`,
`docs/phase0-tmux-results.jsonl`). Phase 1 (rendering proof of concept) is in
progress: configuration validation, Markdown Mermaid block discovery and
asynchronous `mmdc` PNG/SVG rendering are implemented, while inline display
is not wired up yet.

## Requirements

- Neovim 0.13+ with `vim.ui.img` (experimental API).
- A terminal supporting the Kitty graphics protocol (Ghostty verified).
- Official Mermaid CLI (`mmdc`) available on `PATH` for rendering. `mmdc`
  requires `chrome-headless-shell` in Puppeteer's cache or
  `PUPPETEER_EXECUTABLE_PATH` pointing to an installed Chromium.
- Inside tmux 3.3+: `set -g allow-passthrough on` (DCS passthrough transport
  required; bare `vim.ui.img` sequences are consumed by tmux).

## Setup

Add the plugin directory to your Neovim runtimepath and call `setup`:

```lua
require('mermaid').setup({
  enabled = true,
  render = {
    executable = 'mmdc',
    debounce_ms = 300,
    concurrency = 2,
    theme = 'default',
    background = 'transparent',
  },
  display = {
    enabled = true,
    max_width = nil,
    max_height = nil,
    alignment = 'center',
  },
  editing = {
    mode = 'hybrid',
    reveal_on_cursor = true,
  },
  cache = {
    enabled = true,
    max_size_mb = 256,
  },
  diagnostics = {
    enabled = true,
  },
})
```

Invalid options raise an explicit error during `setup`. See `doc/mermaid.txt`
for the configuration reference.

## Development

```sh
make check              # fixtures + headless API/unit tests + typecheck + width
make verify             # check plus real mmdc integration checks
make test-wizard        # deterministic Phase 0 wizard catalog checks
make test-tmux-wizard   # deterministic tmux wizard catalog checks
make test-menu          # deterministic opt-in menu catalog checks
make wizards            # opt-in interactive wizard menu (never in check/CI)
```

See `SPEC.md` for the authoritative product specification and `AGENTS.md` for
engineering standards.
