# AGENTS.md — mermaid.nvim

## Project mission

Build `mermaid.nvim`, a native Neovim plugin that renders Mermaid diagrams inline inside Markdown buffers using Neovim's built-in `vim.ui.img` API.

The complete product specification is maintained in `SPEC.md`.

**Read `SPEC.md` before implementing project functionality.** It is the authoritative source for product requirements, architectural boundaries, technical constraints and acceptance criteria.

## 1. Global development standards

Follow the globally defined OpenCode instructions and coding standards.

Do not redefine or override global agent policies in this file.

In particular:
- Follow the global code quality and maintainability standards.
- Prefer straightforward solutions over unnecessary abstraction.
- Avoid unnecessary dependencies.
- Do not silently swallow errors.
- Preserve existing functionality.
- Avoid unrelated changes.
- Write and run appropriate tests.
- Clearly distinguish verified facts, assumptions and recommendations.
- Respect all global approval requirements.

Project-specific instructions below supplement those global standards.

## 2. Project constraints

### Language and platform

- Implementation language: Lua.
- Target: Neovim 0.13+.
- Primary image API: `vim.ui.img`.
- Primary rendering engine: official Mermaid CLI (`mmdc`).
- Initial document support: Markdown only.
- Initial diagram format: Mermaid fenced code blocks.
- Initial output format: PNG.

### Dependency policy

Do not introduce unnecessary runtime dependencies.

In particular:
- Do not require `image.nvim`.
- Do not require Snacks.
- Do not require a browser preview.
- Do not require `nvim-treesitter` as a plugin dependency.
- Use Neovim's built-in APIs wherever practical.

Mermaid CLI is an external executable and must be checked for availability.

Do not automatically install Node.js, npm packages, Chromium, Mermaid CLI or other dependencies without explicit approval.

### Native image API

All `vim.ui.img` interactions must pass through the display adapter.

Never distribute direct image API calls across document, manager or renderer modules.

Treat `vim.ui.img` as experimental.

Verify its actual behaviour against the installed Neovim version instead of assuming API semantics from examples or previous implementations.

Do not claim buffer-relative image positioning until experimentally demonstrated.

## 3. Architectural boundaries

Maintain separation between the following responsibilities:

### Document

Owns:
- Markdown Mermaid block discovery.
- Source ranges.
- Parser integration.
- Stable diagram identity.
- Source-change detection.

### Manager

Owns:
- Diagram lifecycle.
- Per-buffer and per-window state.
- Rendering scheduling.
- State transitions.
- Cache coordination.
- Stale-result rejection.

### Renderer

Owns:
- Rendering backend interface.
- Mermaid CLI integration.
- Asynchronous process execution.
- Temporary source/output files.
- Exit status and diagnostics.
- Output validation.

### Cache

Owns:
- Content hashes.
- Rendering configuration hashes.
- Cache lookup and invalidation.
- Cache persistence.
- Cache cleanup.

### Display

Owns:
- `vim.ui.img` integration.
- Image identifiers.
- Image positioning.
- Source concealment.
- Vertical layout reservation.
- Scroll and resize synchronization.
- Image cleanup.

Do not allow architectural responsibilities to leak between these components.

Avoid introducing abstractions that have no real consumer.

## 4. Mandatory initial investigation

Before implementing the complete plugin, investigate the technical feasibility of inline image placement.

This is the most important engineering risk in the project.

Create a minimal prototype that verifies:

1. `vim.ui.img.set()` can display PNG image data.
2. `vim.ui.img.get()` and `vim.ui.img.del()` behave as expected.
3. Image positioning is understood.
4. Images remain correctly aligned when the buffer scrolls.
5. Window resizing does not detach images.
6. Two windows showing the same buffer can display diagrams correctly.
7. Concealed source and virtual lines can provide a satisfactory layout.
8. Image replacement and cleanup are reliable.

Document the findings and the chosen layout strategy.

If the API cannot support the intended experience reliably, report the limitation and propose alternatives before building on an unproven assumption.

Do not disguise a technical limitation with a fragile workaround.

## 5. Implementation workflow

Work incrementally.

Before implementing a milestone:

1. Read the relevant sections of `SPEC.md`.
2. Inspect the existing repository structure.
3. Identify the smallest implementation that satisfies the requirement.
4. Identify technical uncertainties.
5. Define appropriate tests.
6. Implement without changing unrelated components.

After implementation:

1. Run relevant unit tests.
2. Run integration tests where applicable.
3. Run static analysis and formatting checks.
4. Inspect the diff.
5. Explain what changed.
6. Report test results and outstanding limitations.

Update `SPEC.md` if an experimentally verified architectural decision changes.

Do not silently change project requirements.

## 6. Asynchronous rendering requirements

Rendering must never block Neovim's event loop.

Use Neovim's supported asynchronous process APIs.

Requirements:

- Debounce source changes.
- Avoid duplicate concurrent renders for identical inputs.
- Track render-job identity.
- Reject stale results.
- Validate output before displaying it.
- Preserve the last successful image when a new render fails.
- Clean up temporary resources.
- Handle process errors explicitly.
- Limit concurrent rendering jobs.

Never assume an asynchronous callback is still valid when it executes.

Before applying its result, verify that:
- The buffer still exists.
- The diagram still exists.
- The initiating source version is still current.
- The render configuration remains compatible.

## 7. Buffer integrity

The Markdown document is user-owned content.

Rendering must never:
- Rewrite Mermaid source.
- Replace code blocks with image references.
- Insert generated image paths into the document.
- Modify unrelated text.
- Lose edits during source/rendered transitions.

Use Neovim decorations, extmarks and image presentation rather than modifying document content.

All temporary presentation state must be removable without affecting the original document.

## 8. Testing requirements

Tests are mandatory.

Maintain separate coverage for:

### Unit tests

- Markdown fenced-block parsing.
- Mermaid language identification.
- Source range tracking.
- Diagram identity.
- Content hashing.
- Cache invalidation.
- State transitions.
- Stale asynchronous result handling.
- Configuration validation.

### Integration tests

- Mermaid CLI execution.
- Asynchronous rendering.
- Multiple diagrams.
- Editing and undo.
- Cursor-aware transitions.
- Invalid Mermaid syntax.
- Cache reuse.
- Buffer/window cleanup.

### Real-environment tests

Mocking `vim.ui.img` is insufficient to validate visual placement.

Test the actual API in a supported Neovim terminal environment.

Prioritize:
- Image placement.
- Scrolling.
- Resizing.
- Splits.
- Multiple windows showing the same buffer.
- Concealment and virtual-line layout.
- Resource cleanup.

Do not mark a feature complete merely because its mocked tests pass.

## 9. Error handling

Errors must be actionable.

Examples include:
- Unsupported Neovim version.
- Missing `vim.ui.img`.
- Unsupported terminal graphics capability.
- Missing Mermaid CLI executable.
- Invalid Mermaid source.
- Renderer process failure.
- Invalid or missing output image.
- Cache read/write failure.
- Invalid configuration.

Provide useful diagnostics through Neovim's notification or diagnostic facilities.

Do not silently disable features or swallow failures.

Graceful degradation is acceptable when the user is informed.

## 10. Scope discipline

The initial release supports Markdown and Mermaid only.

Do not implement:
- D2.
- PlantUML.
- Graphviz.
- Standalone `.mmd` documents.
- Browser previews.
- Floating-window preview systems.
- ASCII rendering.
- Graphical diagram editing.

These may be investigated in future versions, but they must not complicate the initial architecture.

Do not implement speculative features simply because the architecture could accommodate them.

## 11. Documentation

Maintain:

- `SPEC.md`: authoritative project specification.
- `README.md`: installation, setup, configuration and usage.
- `doc/mermaid.txt`: Neovim help documentation.
- Inline Lua documentation for public APIs.

Document actual behaviour, not intended behaviour.

Clearly document experimental API dependencies and terminal compatibility limitations.

## 12. Git and approval boundaries

Follow the global approval policy for all modifying Git operations.

Never commit changes unless explicitly requested.

Do not install dependencies, execute untrusted scripts, use elevated privileges or perform destructive operations without the required explicit approval.

Read-only inspection and testing within the authorized project environment are encouraged.

## 13. Definition of done

A milestone is complete only when:

- Its requirements are implemented.
- Relevant tests pass.
- Existing functionality remains intact.
- Error conditions are handled.
- Documentation is updated where necessary.
- The implementation respects the architecture.
- Remaining limitations are explicitly reported.

The overall project is complete only when all v1 acceptance criteria in `SPEC.md` are satisfied.

## 14. Guiding principle

**The diagram belongs to the document, not to a preview window.**

Every architectural and implementation decision should support a seamless experience in which users can read, edit and understand Mermaid diagrams without leaving Neovim.
