# mermaid.nvim — Project Specification

**Project:** mermaid.nvim  
**Status:** Initial specification  
**Target:** Neovim 0.13+  
**Implementation:** Lua  
**Primary renderer:** Mermaid CLI (`mmdc`)  
**Presentation:** Native `vim.ui.img`  
**Scope:** Markdown documents with Mermaid fenced code blocks

---

## 1. Vision

Build a lightweight Neovim plugin that renders Mermaid diagrams directly inside the original Markdown buffer.

The user must be able to read and edit technical documentation without leaving Neovim, opening a browser, launching an external preview window, or switching to another application.

The defining experience is hybrid editing:

- Mermaid code blocks are rendered as inline diagrams by default.
- Moving the cursor into a Mermaid block reveals its source code.
- Moving the cursor outside the block restores its rendered representation.
- Changes are rendered automatically after a short debounce.
- The original Markdown document is never modified by rendering.

The plugin should feel like a native extension of Neovim rather than a separate preview application.

## 2. Goals

### 2.1 Required for v1

1. Render Mermaid fenced code blocks inside Markdown buffers.
2. Use `vim.ui.img` as the primary image presentation API.
3. Support multiple independent diagrams in a single buffer.
4. Implement cursor-aware source/rendered transitions.
5. Automatically render source changes.
6. Render asynchronously without blocking the editor.
7. Cache rendered diagrams by content and rendering configuration.
8. Keep image positions synchronized with scrolling and window resizing.
9. Handle invalid Mermaid syntax without destroying the previous successful rendering.
10. Clean up images, jobs and temporary resources correctly.
11. Provide manual rendering commands and useful diagnostics.
12. Never modify the original Markdown content as a side effect of rendering.

### 2.2 Explicit non-goals for v1

- Browser-based previews.
- Floating-window or split-based primary previews.
- ASCII rendering.
- Editing diagrams through graphical interfaces.
- D2, PlantUML and other diagram languages.
- Standalone `.mmd` support.
- Mouse-based node selection or diagram interaction.
- Automatic Markdown formatting.
- A dependency on `image.nvim`, Snacks or other image plugins.

## 3. User experience

### 3.1 Rendered state

A Mermaid block is represented by its rendered image at its original document location.

The source is concealed while the diagram is rendered.

The image must appear as part of the reading experience, preserving the surrounding Markdown structure.

### 3.2 Source-editing state

When the cursor enters a Mermaid fenced block:

1. Remove or hide its displayed image.
2. Reveal the original Mermaid source.
3. Preserve normal editing behaviour.
4. Continue tracking changes to the block.

When the cursor leaves the block:

1. Schedule a render if the source changed.
2. Display the latest successful image.
3. Restore the rendered representation.

Transitions must not cause cursor jumps, unexpected buffer modifications or loss of user edits.

### 3.3 Update behaviour

Use instant live updates with configurable debouncing.

Default debounce: 300 ms.

A change should only invalidate the diagram containing the edited source. Unmodified diagrams must retain their cached images.

Rendering results must be associated with the source version that initiated the job. A stale asynchronous result must never replace a newer result.

### 3.4 Failure behaviour

If rendering fails:

- Preserve the original source.
- Show a useful diagnostic.
- Keep the last successful image available when safe to do so.
- Never replace a valid image with a broken or partial output.
- Allow the user to retry manually.

## 4. Technical foundation

### 4.1 Neovim compatibility

Minimum version: Neovim 0.13.

Use the built-in `vim.ui.img` API as the default presentation backend.

The API is experimental. All direct interactions with it must be isolated behind a dedicated adapter.

The plugin must detect API availability and report unsupported environments clearly.

Do not silently substitute another image backend.

### 4.2 Terminal compatibility

The initial target is terminals supporting the Kitty graphics protocol.

The plugin must detect whether image presentation is available and explain incompatibility during setup or rendering.

Terminal compatibility must be tested independently from Neovim version compatibility.

### 4.3 Mermaid renderer

Primary backend: official Mermaid CLI.

Executable: `mmdc`.

Expected rendering output: PNG.

SVG should remain available for export and future workflows.

Do not invoke the renderer through shell-concatenated commands. Use argument-list process execution and explicit input/output paths.

The renderer must be replaceable through a backend interface.

### 4.4 Markdown detection

Detect fenced code blocks whose language identifier is `mermaid`.

Use Tree-sitter Markdown parsing when available.

The plugin must not require `nvim-treesitter` as a runtime dependency.

If a reliable Tree-sitter parser is unavailable, provide a conservative Markdown fenced-block scanner or report that automatic detection is unavailable. Do not silently misidentify nested or malformed blocks.

Support:
- Backtick fences.
- Tilde fences.
- Variable fence lengths.
- Language identifiers with optional metadata.
- Multiple Mermaid blocks.
- Empty and incomplete blocks during editing.

Do not detect Mermaid text outside fenced code blocks.

## 5. Critical engineering spike: image layout

This is the first implementation milestone.

`vim.ui.img` provides image placement, but the plugin must establish how image coordinates interact with buffer rows, windows, scrolling and screen layout.

Do not assume that placing an image at a particular row automatically anchors it to a buffer location.

### Questions to prove

1. Are image coordinates screen-grid-relative or otherwise associated with a window?
2. How do images behave when their underlying buffer scrolls?
3. Can images be positioned independently in two windows showing the same buffer?
4. How do images interact with concealed lines?
5. Can virtual lines reserve sufficient vertical space for an image?
6. What happens when the window is resized?
7. Can image positioning be updated without destroying and recreating the image?
8. How does cleanup behave when a buffer or window closes?

### Required prototype

Create a minimal independent prototype that:

- Loads a PNG.
- Places it at a known position.
- Scrolls the buffer.
- Resizes the window.
- Opens a second window showing the same buffer.
- Hides and reveals source lines.
- Adds and removes virtual lines.
- Deletes the image.

Document the observed behaviour and limitations.

### Layout strategy

The final implementation must provide a document-layout adapter that coordinates:

- Source concealment.
- Image positioning.
- Vertical space reservation.
- Window-specific placement.
- Scroll synchronization.
- Resize synchronization.

Use extmarks and virtual lines where appropriate, but validate their interaction with `vim.ui.img` experimentally.

If reliable native inline placement cannot be achieved with the current API, stop and document the limitation rather than implementing a fragile approximation.

## 6. Architecture

Maintain strict separation between document parsing, diagram lifecycle, rendering and presentation.

### 6.1 Document layer

Responsibilities:
- Discover Mermaid blocks.
- Track source ranges.
- Detect source changes.
- Maintain stable block identities.
- Reconcile parser changes with existing diagrams.

A diagram should have an identity independent of its current line number.

Use extmarks where suitable for tracking source boundaries through edits.

### 6.2 Manager layer

Responsibilities:
- Own diagram lifecycle.
- Coordinate rendering requests.
- Maintain per-buffer and per-window state.
- Manage cache access.
- Reject stale rendering results.
- Schedule cleanup.
- Coordinate source/rendered transitions.

### 6.3 Rendering layer

Responsibilities:
- Define a backend interface.
- Validate renderer availability.
- Write source to controlled temporary files.
- Invoke the renderer asynchronously.
- Capture stdout, stderr and exit status.
- Validate generated output.
- Return structured results.

Rendering must never block the Neovim event loop.

### 6.4 Display layer

Responsibilities:
- Encapsulate `vim.ui.img`.
- Maintain image identifiers.
- Convert document layout into image positions.
- Coordinate concealment and virtual lines.
- Handle resizing and scrolling.
- Manage image replacement and deletion.

No other module should call `vim.ui.img` directly.

### 6.5 Cache layer

Responsibilities:
- Calculate content hashes.
- Include rendering configuration and backend identity in cache keys.
- Store successful PNG output.
- Avoid duplicate rendering.
- Validate cache entries.
- Clean up old cache data according to configurable limits.

A cache key must account for at least:

- Mermaid source.
- Mermaid CLI/backend version.
- Rendering theme.
- Background configuration.
- Relevant renderer options.

## 7. Proposed project structure

```text
mermaid.nvim/
├── AGENTS.md
├── SPEC.md
├── README.md
├── LICENSE
├── Makefile
├── stylua.toml
├── .luacheckrc
├── lua/
│   └── mermaid/
│       ├── init.lua
│       ├── config.lua
│       ├── commands.lua
│       ├── health.lua
│       ├── document/
│       │   ├── init.lua
│       │   ├── parser.lua
│       │   ├── scanner.lua
│       │   └── ranges.lua
│       ├── manager/
│       │   ├── init.lua
│       │   ├── state.lua
│       │   ├── scheduler.lua
│       │   └── lifecycle.lua
│       ├── renderer/
│       │   ├── init.lua
│       │   ├── backend.lua
│       │   └── mermaid_cli.lua
│       ├── cache/
│       │   └── init.lua
│       └── display/
│           ├── init.lua
│           ├── image.lua
│           ├── layout.lua
│           └── conceal.lua
├── plugin/
│   └── mermaid.lua
├── tests/
│   ├── minimal_init.lua
│   ├── unit/
│   ├── integration/
│   └── fixtures/
└── doc/
    └── mermaid.txt
```

The structure is a proposed starting point, not a requirement to create empty modules. Introduce modules when they have real responsibilities.

## 8. State model

Each diagram should maintain:

- Stable identifier.
- Buffer identifier.
- Source start and end extmarks.
- Current source hash.
- Last successfully rendered hash.
- Rendering configuration hash.
- Render state.
- Current source/rendered mode.
- Active render job identifier.
- Cache path.
- Last successful image path.
- Associated image identifiers.
- Per-window layout information.

Suggested rendering states:

- `uninitialized`
- `dirty`
- `queued`
- `rendering`
- `rendered`
- `error`

A failed render must not destroy the previous successful rendering.

All asynchronous operations must verify that the diagram still exists and that the initiating source version is current.

## 9. Lifecycle and events

Monitor relevant Neovim events, including:

- `BufEnter`
- `BufWinEnter`
- `BufLeave`
- `BufWritePost`
- `TextChanged`
- `TextChangedI`
- `CursorMoved`
- `CursorMovedI`
- `WinScrolled`
- `WinResized`
- `WinClosed`
- `BufWipeout`
- `TabEnter`

Do not blindly attach expensive handlers to every event.

Use event coalescing, scheduling and state comparisons to avoid unnecessary work.

The system must correctly handle:

- Multiple diagrams in one buffer.
- Multiple windows displaying one buffer.
- Buffer reloads.
- Undo and redo.
- Rapid typing.
- Deletion of diagram blocks.
- Window closure.
- Buffer closure.
- Renderer termination.
- Plugin shutdown or reconfiguration.

## 10. Performance requirements

Initial engineering targets:

| Operation | Target |
|---|---:|
| Buffer scanning | Under 10 ms for a typical document |
| Unchanged diagram cache lookup | Under 5 ms |
| Editor blocking during rendering | 0 ms |
| Duplicate concurrent renders | Prevented |
| Stale render replacement | Never |
| Unmodified diagram rerendering | Avoided |

Targets are measurement goals, not assumed results.

Measure:
- Parser and scanner latency.
- Cache lookup latency.
- Rendering duration.
- Number of rendering processes.
- Image replacement latency.
- Scroll/resize layout-update cost.
- Memory and temporary disk usage.

Use representative documents containing 1, 10 and 50 diagrams.

## 11. Configuration

Proposed public configuration:

```lua
require("mermaid").setup({
  enabled = true,

  render = {
    executable = "mmdc",
    debounce_ms = 300,
    concurrency = 2,
    theme = "default",
    background = "transparent",
  },

  display = {
    enabled = true,
    max_width = nil,
    max_height = nil,
    alignment = "center",
  },

  editing = {
    mode = "hybrid",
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

These are initial API proposals. Finalize options only after validating their implementation and semantics.

Configuration must be validated. Invalid values should produce explicit errors.

## 12. Commands

Proposed commands:

| Command | Behaviour |
|---|---|
| `:MermaidEnable` | Enable rendering in current buffer |
| `:MermaidDisable` | Disable rendering and clean up current buffer |
| `:MermaidToggle` | Toggle rendering |
| `:MermaidRender` | Render current or all diagrams |
| `:MermaidRenderAll` | Render all Mermaid blocks |
| `:MermaidRefresh` | Force rendering, bypassing cache |
| `:MermaidSource` | Reveal current diagram source |
| `:MermaidPreview` | Restore current diagram rendering |
| `:MermaidHealth` | Check API and renderer availability |

Avoid adding commands that duplicate existing functionality.

## 13. Testing strategy

### Unit tests

Test:
- Markdown fence detection.
- Mermaid language identification.
- Range tracking.
- Stable identity reconciliation.
- Content hashing.
- Cache key construction.
- Cache invalidation.
- State transitions.
- Stale job rejection.
- Configuration validation.

### Integration tests

Test:
- Real Mermaid CLI rendering.
- Multiple diagrams.
- Editing and undo.
- Cursor-aware transitions.
- Invalid syntax.
- Cache hits.
- Buffer reload.
- Buffer and window cleanup.
- Concurrent render requests.

### Visual and terminal tests

Test on a real Neovim 0.13+ environment with Kitty graphics support.

Specifically test:
- Image placement.
- Scrolling.
- Window resizing.
- Split windows.
- Multiple windows showing the same buffer.
- Source concealment.
- Virtual-line space reservation.
- Image cleanup.

Mocking `vim.ui.img` is acceptable for unit tests but is not a substitute for real integration testing.

## 14. Development milestones

### Phase 0 — API and layout feasibility

Deliver:
- Minimal `vim.ui.img` prototype.
- Coordinate and lifecycle investigation.
- Scrolling and resizing experiment.
- Multiple-window experiment.
- Documented layout strategy.

Exit criterion: demonstrate reliable inline placement or explicitly document the blocking limitation.

### Phase 1 — Rendering proof of concept

Deliver:
- Markdown Mermaid detection.
- Mermaid CLI integration.
- Asynchronous PNG rendering.
- One rendered image per diagram.
- Basic cleanup.

### Phase 2 — Hybrid editing

Deliver:
- Cursor-aware source reveal.
- Source concealment.
- Vertical layout reservation.
- Multiple diagram support.
- Correct transitions.

### Phase 3 — Live rendering and cache

Deliver:
- Debounced updates.
- Content-addressable cache.
- Concurrent render scheduling.
- Stale-result rejection.
- Previous-image preservation.

### Phase 4 — Reliability and polish

Deliver:
- Window-aware layout.
- Scroll and resize synchronization.
- Diagnostics.
- Commands.
- Health checks.
- Documentation.
- Full test coverage.

### Phase 5 — Release

Deliver:
- Stable public API.
- Installation instructions.
- Configuration reference.
- Known limitations.
- Compatibility documentation.
- Versioned release.

## 15. Acceptance criteria

Version 1 is complete when:

1. A Markdown document containing Mermaid blocks displays diagrams inside the original buffer.
2. The source is editable through automatic cursor-aware transitions.
3. Changes trigger live rendering after the configured debounce.
4. Multiple diagrams work independently.
5. Scrolling and resizing do not leave images detached from their document positions.
6. Multiple windows do not produce incorrect image placements.
7. Rendering never blocks the editor.
8. Old asynchronous jobs cannot overwrite newer output.
9. Invalid source produces useful diagnostics.
10. Previous valid renderings survive rendering failures.
11. Cache reuse works correctly.
12. All resources are cleaned up.
13. No original Markdown content is modified by rendering.

---

## 16. Design principles

- Native Neovim experience over external preview workflows.
- Simplicity over premature abstraction.
- Explicit lifecycle management.
- Independent diagram state.
- Asynchronous operations by default.
- Reliable rendering over visual tricks.
- No unnecessary runtime dependencies.
- Replaceable rendering backend.
- Preserve user content under all circumstances.
- Validate experimental APIs before depending on their behaviour.

The most important requirement is that diagrams must behave like part of the document, not like floating decorations that happen to appear over it.
