---Configuration defaults and validation for mermaid.nvim.
---@class MermaidConfig
---@field enabled boolean
---@field render MermaidRenderConfig
---@field display MermaidDisplayConfig
---@field editing MermaidEditingConfig
---@field cache MermaidCacheConfig
---@field diagnostics MermaidDiagnosticsConfig

---@class MermaidRenderConfig
---@field executable string
---@field debounce_ms integer
---@field concurrency integer
---@field theme string
---@field background string

---@class MermaidDisplayConfig
---@field enabled boolean
---@field max_width? integer
---@field max_height? integer
---@field alignment string

---@class MermaidEditingConfig
---@field mode string
---@field reveal_on_cursor boolean

---@class MermaidCacheConfig
---@field enabled boolean
---@field max_size_mb integer

---@class MermaidDiagnosticsConfig
---@field enabled boolean

local M = {}

---@type MermaidConfig
M.defaults = {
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
}

---Optional keys whose default value is nil (Lua tables cannot store them).
---@type table<string, table<string, boolean>>
local OPTIONAL_KEYS = {
  display = { max_width = true, max_height = true },
}

---Recursively copy a config table, rejecting unknown keys.
---@param defaults table<string, any>
---@param user table<string, any>
---@param path string
---@param optional table<string, boolean>?
---@return table<string, any>
local function merge(defaults, user, path, optional)
  local result = vim.deepcopy(defaults)
  for key, value in pairs(user) do
    local field_path = path == '' and tostring(key) or (path .. '.' .. tostring(key))
    local default = defaults[key]
    local allowed = default ~= nil or (optional ~= nil and optional[key] == true)
    if not allowed then
      error('mermaid: unknown configuration option ' .. field_path, 3)
    elseif type(default) == 'table' then
      if type(value) ~= 'table' then
        error('mermaid: ' .. field_path .. ' must be a table', 3)
      end
      result[key] = merge(default, value, field_path, OPTIONAL_KEYS[field_path])
    else
      result[key] = value
    end
  end
  return result
end

---@param value any
---@param path string
---@return string
local function require_string(value, path)
  if type(value) ~= 'string' or value == '' then
    error('mermaid: ' .. path .. ' must be a non-empty string', 3)
  end
  return value
end

---@param value any
---@param path string
---@return boolean
local function require_boolean(value, path)
  if type(value) ~= 'boolean' then
    error('mermaid: ' .. path .. ' must be a boolean', 3)
  end
  return value
end

---@param value any
---@param path string
---@param min integer
---@return integer
local function require_integer(value, path, min)
  if type(value) ~= 'number' or value ~= math.floor(value) or value < min then
    error(string.format('mermaid: %s must be an integer >= %d', path, min), 3)
  end
  return value
end

---Validate and merge user configuration against defaults.
---Raises an actionable error on invalid input.
---@param opts? table<string, any>
---@return MermaidConfig
function M.validate(opts)
  if opts ~= nil and type(opts) ~= 'table' then
    error('mermaid: setup options must be a table', 3)
  end
  local cfg = merge(M.defaults, opts or {}, '')

  require_boolean(cfg.enabled, 'enabled')
  require_string(cfg.render.executable, 'render.executable')
  require_integer(cfg.render.debounce_ms, 'render.debounce_ms', 0)
  require_integer(cfg.render.concurrency, 'render.concurrency', 1)
  require_string(cfg.render.theme, 'render.theme')
  require_string(cfg.render.background, 'render.background')

  require_boolean(cfg.display.enabled, 'display.enabled')
  if cfg.display.max_width ~= nil then
    require_integer(cfg.display.max_width, 'display.max_width', 1)
  end
  if cfg.display.max_height ~= nil then
    require_integer(cfg.display.max_height, 'display.max_height', 1)
  end
  if cfg.display.alignment ~= 'center' and cfg.display.alignment ~= 'left' and cfg.display.alignment ~= 'right' then
    error('mermaid: display.alignment must be center, left or right', 3)
  end

  if cfg.editing.mode ~= 'hybrid' then
    error('mermaid: editing.mode must be hybrid', 3)
  end
  require_boolean(cfg.editing.reveal_on_cursor, 'editing.reveal_on_cursor')

  require_boolean(cfg.cache.enabled, 'cache.enabled')
  require_integer(cfg.cache.max_size_mb, 'cache.max_size_mb', 1)
  require_boolean(cfg.diagnostics.enabled, 'diagnostics.enabled')

  return cfg
end

return M
