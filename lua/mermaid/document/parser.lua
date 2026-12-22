---Tree-sitter Markdown parser integration.
---
---Uses Neovim's built-in vim.treesitter when a Markdown parser is installed.
---Never requires nvim-treesitter as a plugin dependency. Returns nil when the
---parser or grammar is unavailable so the document layer can use the scanner.
local ranges = require('mermaid.document.ranges')
local scanner = require('mermaid.document.scanner')

local M = {}

---Find fenced code blocks in a Markdown buffer using Tree-sitter.
---@param buf integer buffer handle
---@param lines string[] current buffer lines
---@return table[]? blocks or nil when Tree-sitter is unavailable
function M.parse(buf, lines)
  local ok, parser = pcall(vim.treesitter.get_parser, buf, 'markdown')
  if not ok or not parser then
    return nil
  end
  local tree_ok, trees = pcall(parser.parse, parser)
  if not tree_ok or not trees or not trees[1] then
    return nil
  end
  local query_ok, query = pcall(vim.treesitter.query.parse, 'markdown', '(fenced_code_block) @block')
  if not query_ok or not query then
    return nil
  end

  local root = trees[1]:root()
  local blocks = {}
  for _, node in query:iter_captures(root, buf) do
    local start_row, _, end_row = node:start(), node:end_()
    local info = ''
    local has_end = false
    for child in node:iter_children() do
      if child:type() == 'info_string' then
        info = vim.treesitter.get_node_text(child, buf) or ''
      elseif child:type() == 'fence_end' or child:type() == 'closing_fence' then
        has_end = true
      end
    end
    local opening = scanner.parse_fence(lines[start_row + 1] or '')
    if opening and end_row >= 1 then
      local last_line = lines[end_row] or ''
      has_end = has_end or scanner.is_closing(last_line, opening)
    end
    local lang = info:match('^%S+')
    if lang and lang:lower() == 'mermaid' then
      local last_row = has_end and (end_row - 1) or (#lines - 1)
      local last_source = has_end and (last_row - 1) or last_row
      local source = ranges.source_lines(lines, start_row, last_source)
      blocks[#blocks + 1] = {
        start_row = start_row,
        end_row = last_row,
        info = vim.trim(info),
        incomplete = not has_end,
        source = source,
        hash = ranges.content_hash(source),
      }
    end
  end

  table.sort(blocks, function(a, b)
    return a.start_row < b.start_row
  end)
  return blocks
end

return M
