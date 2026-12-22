---Rendering backend interface and structured result validation.
local M = {}

---@class MermaidRenderRequest
---@field source string Mermaid diagram source
---@field executable string renderer executable
---@field theme string Mermaid theme
---@field background string Mermaid background
---@field format? 'png'|'svg' output format (default 'png')

---@class MermaidRenderResult
---@field ok boolean whether rendering produced valid output
---@field output_path? string temporary output path (cleaned before callback)
---@field bytes? string PNG or SVG bytes read before cleanup
---@field stdout string captured stdout
---@field stderr string captured stderr
---@field code? integer process exit code
---@field error? string actionable error message

---@class MermaidBackend
---@field name string backend identifier used in cache keys
---@field available fun(executable: string): boolean, string?
---@field render fun(request: MermaidRenderRequest, callback: fun(result: MermaidRenderResult)): fun()?

M.PNG_SIGNATURE = '\137PNG\r\n\26\n'

---Build a structured failure result.
---@param message string actionable error
---@param stdout? string
---@param stderr? string
---@param code? integer
---@return MermaidRenderResult
function M.failure(message, stdout, stderr, code)
  return {
    ok = false,
    stdout = stdout or '',
    stderr = stderr or '',
    code = code,
    error = message,
  }
end

---Validate PNG bytes read from a renderer output file.
---@param bytes string?
---@return boolean ok
---@return string? error
function M.validate_png(bytes)
  if not bytes or #bytes == 0 then
    return false, 'missing output image'
  end
  if #bytes < #M.PNG_SIGNATURE or bytes:sub(1, #M.PNG_SIGNATURE) ~= M.PNG_SIGNATURE then
    return false, 'invalid PNG output'
  end
  return true, nil
end

---Validate SVG bytes read from a renderer output file.
---@param bytes string?
---@return boolean ok
---@return string? error
function M.validate_svg(bytes)
  if not bytes or #bytes == 0 then
    return false, 'missing output image'
  end
  if not bytes:find('<svg', 1, true) then
    return false, 'invalid SVG output'
  end
  return true, nil
end

return M
