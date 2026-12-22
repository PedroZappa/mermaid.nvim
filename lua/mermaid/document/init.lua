---Document layer: discovers Mermaid fenced blocks and assigns stable identities.
local parser = require('mermaid.document.parser')
local ranges = require('mermaid.document.ranges')
local scanner = require('mermaid.document.scanner')

local M = {}

M.parser = parser
M.ranges = ranges
M.scanner = scanner

---Discover Mermaid diagrams in a Markdown buffer.
---
---Prefers Tree-sitter Markdown when available; falls back to the conservative
---scanner when the grammar is missing or finds no blocks in malformed input.
---Identity is derived from content hash plus occurrence order, independent of
---line numbers.
---@param buf integer buffer handle
---@param lines? string[] optional snapshot; defaults to current buffer lines
---@return table[] ordered blocks with `id`, `start_row`, `end_row`, `source`, `hash`
function M.find(buf, lines)
  lines = lines or vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local parsed = parser.parse(buf, lines)
  local blocks = (parsed and #parsed > 0) and parsed or scanner.scan(lines)
  for index, block in ipairs(blocks) do
    block.id = block.hash:sub(1, 12) .. ':' .. tostring(index)
    block.buffer = buf
  end
  return blocks
end

return M
