---Source range helpers for Mermaid fenced blocks.
---All buffer rows are 0-indexed; Lua line arrays are 1-indexed.
local M = {}

---Extract the Mermaid source between fences (excluding the fence lines).
---@param lines string[] full buffer lines
---@param start_row integer 0-indexed opening fence row
---@param last_source_row integer 0-indexed last line that belongs to the source
---@return string[] source lines
function M.source_lines(lines, start_row, last_source_row)
  local from = start_row + 2
  local to = last_source_row + 1
  local source = {}
  for index = from, to do
    source[#source + 1] = lines[index] or ''
  end
  return source
end

---Hash diagram source for identity and cache lookup.
---@param source string[] lines between fences
---@return string hex sha256 digest
function M.content_hash(source)
  return vim.fn.sha256(table.concat(source, '\n'))
end

---Whether a 0-indexed row lies inside an inclusive block range.
---@param range {start_row: integer, end_row: integer}
---@param row integer 0-indexed row
---@return boolean
function M.range_contains(range, row)
  return row >= range.start_row and row <= range.end_row
end

return M
