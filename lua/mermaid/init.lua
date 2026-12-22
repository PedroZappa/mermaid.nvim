---mermaid.nvim — inline Mermaid diagrams in Markdown buffers.
local config = require('mermaid.config')

---@class MermaidPlugin
---@field config MermaidConfig?
---@field document table
local M = {
  config = nil,
  document = require('mermaid.document'),
}

---Configure mermaid.nvim. Invalid options raise an actionable error.
---@param opts? table<string, any>
---@return MermaidConfig
function M.setup(opts)
  M.config = config.validate(opts)
  return M.config
end

---Return the active configuration, or defaults if setup has not been called.
---@return MermaidConfig
function M.get_config()
  return M.config or config.validate({})
end

return M
