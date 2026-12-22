---Transport adapter for running vim.ui.img inside tmux via DCS passthrough.
---
---tmux 3.3+ with `allow-passthrough on` forwards DCS `tmux;` sequences to the
---outer terminal verbatim after un-doubling ESC bytes. vim.ui.img emits raw
---Kitty APC/CSI sequences through nvim_ui_send(), which tmux otherwise drops.
---This module wraps that transport only; vim.ui.img remains the image API.
---
---Prototype module: not plugin code. Must not be imported by lua/mermaid/.
local M = {}

local api = vim.api
local ESC = '\027'
local ST = ESC .. '\\'
local DCS_PREFIX = ESC .. 'Ptmux;'

---@type (fun(data: string, ...: any): any)? saved nvim_ui_send
local original_send = nil
---@type boolean whether the transport wrapper is active
local installed = false
---@type table? captured post-wrap sends for diagnostics
local capture = nil

---Wrap a raw escape sequence stream for tmux DCS passthrough.
---Every ESC in the payload is doubled so tmux's DCS parser does not treat an
---inner ST as the end of the wrapper.
---@param sequence string raw escape sequence(s)
---@return string wrapped sequence
function M.wrap(sequence)
  local escaped = sequence:gsub(ESC, ESC .. ESC)
  return DCS_PREFIX .. escaped .. ST
end

---Wrap a raw escape stream only when it contains a Kitty APC command and is
---not already wrapped. Keeps unrelated UI sends untouched and avoids double
---wrapping (including vim.ui.img's VimLeavePre delete-all).
---@param sequence string raw escape sequence(s)
---@return string wrapped or original sequence
function M.wrap_if_needed(sequence)
  if type(sequence) ~= 'string'
    or vim.startswith(sequence, DCS_PREFIX)
    or not sequence:find('\027_G', 1, true) then
    return sequence
  end
  return M.wrap(sequence)
end

---Whether a `tmux -V` output meets the minimum passthrough version.
---@param output string e.g. "tmux 3.8a\n"
---@return boolean
function M.version_supports_passthrough(output)
  local major, minor = output:match('tmux (%d+)%.(%d+)')
  local major_num, minor_num = tonumber(major), tonumber(minor)
  if not major_num or not minor_num then
    return false
  end
  return major_num > 3 or (major_num == 3 and minor_num >= 3)
end

---Whether `tmux show -Apv allow-passthrough` enables passthrough.
---@param output string e.g. "on\n" or "all\n"
---@return boolean
function M.allow_passthrough(output)
  local value = output:match('^%s*(%S+)')
  return value == 'on' or value == 'all'
end

---Parse `tmux display-message -p '#{pane_left} #{pane_top}'` output.
---@param output string e.g. "0 1\n"
---@return integer left 0-indexed pane column within the tmux window
---@return integer top 0-indexed pane row within the tmux window
function M.parse_pane_position(output)
  local left, top = output:match('(%d+)%s+(%d+)')
  return tonumber(left) or 0, tonumber(top) or 0
end

---Parse a Kitty graphics capability reply for a specific query id.
---@param response string full APC reply, e.g. "\027_Gi=4242;OK"
---@param query_id integer
---@return boolean supported
---@return string? msg error detail when the terminal replied with an error
function M.parse_capability_response(response, query_id)
  if type(response) ~= 'string' then
    return false, 'no reply'
  end
  local reply_id = tonumber(response:match('i=(%d+)'))
  if not reply_id or reply_id ~= query_id then
    return false, 'unexpected reply: ' .. response
  end
  local status = response:match(';(.-)%s*$')
  if status == 'OK' then
    return true, nil
  end
  return true, status or 'unknown error'
end

---Check whether tmux passthrough is available in this environment.
---@return boolean ok
---@return string? reason when unavailable
function M.enabled()
  local has_tty = vim.iter(api.nvim_list_uis()):any(function(ui)
    ---@diagnostic disable-next-line: undefined-field
    return ui.stdout_tty
  end)
  if not has_tty then
    return false, 'no UI with stdout_tty'
  end
  if not vim.env.TMUX then
    return false, 'not inside tmux'
  end
  local version = vim.fn.system('tmux -V')
  if not M.version_supports_passthrough(version) then
    return false, 'tmux < 3.3 required: ' .. vim.trim(version)
  end
  local allowed = vim.fn.system('tmux show -Apv allow-passthrough')
  if not M.allow_passthrough(allowed) then
    return false, 'allow-passthrough is not on: ' .. vim.trim(allowed)
  end
  return true, nil
end

---Absolute 0-indexed offset of the Neovim tmux pane in the outer terminal.
---Targets $TMUX_PANE so switching panes cannot snap placements to column one.
---Adds one row for a top pane-border-status title row, which pane_top excludes
---(the same compensation used by strdl.nvim). Failed tmux queries keep 0,0.
---@return integer row_offset
---@return integer col_offset
function M.pane_offset()
  if not vim.env.TMUX then
    return 0, 0
  end
  local target = vim.env.TMUX_PANE
  local args = { 'tmux', 'display-message', '-p' }
  if type(target) == 'string' and target ~= '' then
    args[#args + 1] = '-t'
    args[#args + 1] = target
  end
  args[#args + 1] = '#{pane_left} #{pane_top}'
  local ok, lines = pcall(vim.fn.systemlist, args)
  local left, top = 0, 0
  if ok and type(lines) == 'table' then
    local parsed_left, parsed_top = M.parse_pane_position(lines[1] or '')
    left, top = parsed_left, parsed_top
  end
  local border_ok, border = pcall(vim.fn.systemlist, { 'tmux', 'show-options', '-gv', 'pane-border-status' })
  if border_ok and type(border) == 'table' and (border[1] == 'top' or border[1] == 'top-floating') then
    top = top + 1
  end
  return top, left
end

---Install the nvim_ui_send DCS wrapper. Idempotent.
---@return boolean ok
---@return string? reason when passthrough is unavailable
function M.install()
  if installed then
    return true, nil
  end
  local ok, reason = M.enabled()
  if not ok then
    return false, reason
  end
  original_send = api.nvim_ui_send
  installed = true
  ---@diagnostic disable-next-line: duplicate-set-field
  api.nvim_ui_send = function(data, ...)
    local send = assert(original_send, 'tmux passthrough transport not installed')
    local wrapped = M.wrap_if_needed(data)
    if capture then
      capture[#capture + 1] = wrapped
    end
    return send(wrapped, ...)
  end
  return true, nil
end

---Remove the nvim_ui_send wrapper, restoring the original function.
---@return boolean was_installed
function M.uninstall()
  if not installed then
    return false
  end
  api.nvim_ui_send = original_send
  original_send = nil
  installed = false
  capture = nil
  return true
end

---@return boolean
function M.is_installed()
  return installed
end

---Start recording the actual (post-wrap) UI sends for diagnostics.
---@return nil
function M.capture_start()
  if not capture then
    capture = {}
  end
end

---Stop recording and return the captured post-wrap sequences.
---@return table? sequences
function M.capture_stop()
  local recorded = capture
  capture = nil
  return recorded
end

---@return boolean
function M.is_capturing()
  return capture ~= nil
end

---Send a well-formed Kitty capability query through the passthrough wrapper
---and return the raw APC response for diagnostics. tmux 3.8a swallows or
---mangles replies to DCS-passthrough queries, so NO_RESPONSE is expected there.
---@param opts? {timeout?: integer}
---@return string response raw reply or 'NO_RESPONSE'
---@return integer query_id
function M.probe_reply(opts)
  local timeout = (opts and opts.timeout) or 1000
  local query_id = math.random(1000, 999999)
  local query = string.format('%s_Ga=q,i=%d,s=1,v=1,f=24,t=d;AAAA%s', ESC, query_id, ST)
  local response = 'NO_RESPONSE'
  vim.tty.query_apc(query, { timeout = timeout }, function(resp)
    response = resp
    return true
  end)
  vim.wait(timeout + 100, function()
    return response ~= 'NO_RESPONSE'
  end, 20)
  return response, query_id
end

---Report tmux passthrough capability. Neovim's own probe cannot see through
---tmux (strdl.nvim makes the same observation), so enablement plus a stdout_tty
---UI is the capability signal; visual rendering must still be confirmed.
---@param opts? {timeout?: integer, diagnostic?: boolean}
---@return boolean supported
---@return string? msg advisory detail
function M.supported(opts)
  local ok, reason = M.install()
  if not ok then
    return false, reason
  end
  if opts and opts.diagnostic then
    local response, query_id = M.probe_reply(opts)
    local cap_ok, cap_msg = M.parse_capability_response(response, query_id)
    if cap_ok and not cap_msg then
      return true, nil
    end
    return true, 'capability reply unavailable through tmux ('
      .. (cap_msg or 'NO_RESPONSE') .. '); visual verification required'
  end
  return true, 'Neovim support probe cannot see through tmux; visual verification required'
end

return M
