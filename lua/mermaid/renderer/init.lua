---Renderer backend registry.
local M = {}

M.backends = {
  mermaid_cli = require('mermaid.renderer.mermaid_cli'),
}
M.default_backend = 'mermaid_cli'

---Resolve a backend by name.
---@param name? string
---@return MermaidBackend
function M.get(name)
  name = name or M.default_backend
  local impl = M.backends[name]
  if not impl then
    error('mermaid: unknown renderer backend: ' .. tostring(name), 2)
  end
  return impl
end

---Check backend availability for an executable.
---@param name? string
---@param executable string
---@return boolean ok
---@return string? reason
function M.available(name, executable)
  return M.get(name).available(executable)
end

---Render asynchronously through the named backend.
---@param name? string
---@param request MermaidRenderRequest
---@param callback fun(result: MermaidRenderResult)
---@return fun()? cancel
function M.render(name, request, callback)
  return M.get(name).render(request, callback)
end

return M
