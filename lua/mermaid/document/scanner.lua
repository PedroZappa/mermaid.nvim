---Conservative Markdown fenced-block scanner.
---
---Used when a reliable Tree-sitter Markdown parser is unavailable. Recognises
---backtick and tilde fences of variable length (>=3), up to three leading
---spaces, language identifiers with optional metadata, multiple blocks, and
---incomplete blocks during editing. Never detects Mermaid text outside fences.
local ranges = require('mermaid.document.ranges')

local M = {}

---Parse a fence line into its indent, marker character, length and info string.
---@param line string
---@return {char: string, length: integer, info: string}?
local function parse_fence(line)
  local indent = line:match('^( *)') or ''
  if #indent > 3 then
    return nil
  end
  local body = line:sub(#indent + 1)
  local marker, info = body:match('^(`+)(.-)$')
  if not marker then
    marker, info = body:match('^(~+)(.-)$')
  end
  if not marker or #marker < 3 then
    return nil
  end
  local char = marker:sub(1, 1)
  info = vim.trim(info or '')
  if char == '`' and info:find('`', 1, true) then
    return nil
  end
  return { char = char, length = #marker, info = info }
end

---Whether a fence line closes an opening fence.
---@param line string
---@param opening {char: string, length: integer, info: string}
---@return boolean
local function is_closing(line, opening)
  local fence = parse_fence(line)
  return fence ~= nil
    and fence.char == opening.char
    and fence.length >= opening.length
    and fence.info == ''
end

M.parse_fence = parse_fence
M.is_closing = is_closing

---Whether an info string identifies a Mermaid block.
---@param info string
---@return boolean
local function is_mermaid(info)
  local lang = info:match('^%S+')
  return lang ~= nil and lang:lower() == 'mermaid'
end

---Scan buffer lines for Mermaid fenced blocks.
---@param lines string[]
---@return table[] blocks ordered by start_row
function M.scan(lines)
  local blocks = {}
  local open = nil
  for index, line in ipairs(lines) do
    local row = index - 1
    if not open then
      local fence = parse_fence(line)
      if fence and is_mermaid(fence.info) then
        open = { fence = fence, start_row = row }
      end
    elseif is_closing(line, open.fence) then
      local source = ranges.source_lines(lines, open.start_row, row - 1)
      blocks[#blocks + 1] = {
        start_row = open.start_row,
        end_row = row,
        info = open.fence.info,
        fence_char = open.fence.char,
        fence_len = open.fence.length,
        incomplete = false,
        source = source,
        hash = ranges.content_hash(source),
      }
      open = nil
    end
  end

  if open then
    local last_row = #lines - 1
    local source = ranges.source_lines(lines, open.start_row, last_row)
    blocks[#blocks + 1] = {
      start_row = open.start_row,
      end_row = last_row,
      info = open.fence.info,
      fence_char = open.fence.char,
      fence_len = open.fence.length,
      incomplete = true,
      source = source,
      hash = ranges.content_hash(source),
    }
  end
  return blocks
end

return M
