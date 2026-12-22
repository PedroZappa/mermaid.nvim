---Asynchronous Mermaid CLI (`mmdc`) rendering backend.
---Uses argument-list process execution through vim.system; never shell strings.
local backend = require('mermaid.renderer.backend')

local M = {}

M.name = 'mermaid_cli'

---Check whether the configured mmdc executable is available.
---@param executable string
---@return boolean ok
---@return string? reason
function M.available(executable)
  if type(executable) ~= 'string' or executable == '' then
    return false, 'mermaid CLI executable is not configured'
  end
  if vim.fn.executable(executable) ~= 1 then
    return false, 'mermaid CLI executable not found: ' .. executable
  end
  return true, nil
end

---Build the argument list for one mmdc invocation.
---@param executable string
---@param input_path string
---@param output_path string
---@param theme string
---@param background string
---@param format? 'png'|'svg'
---@return string[]
function M.build_args(executable, input_path, output_path, theme, background, format)
  local ext = format == 'svg' and 'svg' or 'png'
  return {
    executable,
    '-i', input_path,
    '-o', output_path,
    '-e', ext,
    '-t', theme,
    '-b', background,
  }
end

---@param path string
---@return string? bytes
---@return string? error
local function read_file(path)
  local file, err = io.open(path, 'rb')
  if not file then
    return nil, 'cannot read ' .. path .. ': ' .. tostring(err)
  end
  local bytes = file:read('*a')
  file:close()
  return bytes, nil
end

---@param path string
---@param content string
---@return string? error
local function write_file(path, content)
  local file, err = io.open(path, 'wb')
  if not file then
    return 'cannot write ' .. path .. ': ' .. tostring(err)
  end
  file:write(content)
  file:close()
  return nil
end

---@return string path to a fresh temporary working directory
local function make_dir()
  local dir = vim.fn.tempname() .. '-mermaid'
  vim.fn.mkdir(dir, 'p')
  return dir
end

---Render Mermaid source asynchronously.
---The temporary source and output files are removed before {callback} runs;
---the validated output bytes are provided in the result.
---@param request MermaidRenderRequest
---@param callback fun(result: MermaidRenderResult)
---@return fun() cancel kills the running process
function M.render(request, callback)
  local format = request.format or 'png'
  if format ~= 'png' and format ~= 'svg' then
    vim.schedule(function()
      callback(backend.failure('unsupported output format: ' .. tostring(format)))
    end)
    return function() end
  end

  local available, reason = M.available(request.executable)
  if not available then
    vim.schedule(function()
      callback(backend.failure(reason or 'mermaid CLI executable unavailable'))
    end)
    return function() end
  end

  local dir = make_dir()
  local input = dir .. '/source.mmd'
  local output = dir .. '/diagram.' .. format
  local cleanup = function()
    vim.fn.delete(dir, 'rf')
  end

  local write_err = write_file(input, request.source)
  if write_err then
    cleanup()
    vim.schedule(function()
      callback(backend.failure(write_err))
    end)
    return function() end
  end

  local args = M.build_args(request.executable, input, output, request.theme, request.background, format)
  local ok_start, process = pcall(vim.system, args, { stdout = true, stderr = true }, function(result)
    local stdout = result.stdout or ''
    local stderr = result.stderr or ''
    local code = result.code
    local final
    if code ~= 0 then
      local detail = vim.trim(stderr) ~= '' and vim.trim(stderr) or vim.trim(stdout)
      final = backend.failure(
        'mermaid CLI exited with code ' .. tostring(code) .. (detail ~= '' and (': ' .. detail) or ''),
        stdout, stderr, code
      )
    else
      local bytes, read_err = read_file(output)
      local valid, val_err
      if format == 'svg' then
        valid, val_err = backend.validate_svg(bytes)
      else
        valid, val_err = backend.validate_png(bytes)
      end
      if valid then
        final = {
          ok = true,
          output_path = output,
          bytes = bytes,
          stdout = stdout,
          stderr = stderr,
          code = code,
        }
      else
        final = backend.failure(
          (val_err or 'invalid output') .. (read_err and (': ' .. read_err) or ''),
          stdout, stderr, code
        )
      end
    end
    -- vim.system callbacks run in a fast event context; defer Vimscript
    -- cleanup (vim.fn.delete) to the main loop via vim.schedule.
    vim.schedule(function()
      cleanup()
      callback(final)
    end)
  end)

  if not ok_start then
    cleanup()
    local message = 'failed to start mermaid CLI: ' .. tostring(process)
    vim.schedule(function()
      callback(backend.failure(message))
    end)
    return function() end
  end

  return function()
    pcall(function()
      process:kill(15)
    end)
  end
end

return M
