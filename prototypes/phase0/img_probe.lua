---Minimal, self-contained probe for Neovim 0.13's vim.ui.img API.
---
---This is a Phase 0 investigation tool, not plugin code. It intentionally
---keeps all image API calls in one module so the observed behaviour can be
---reviewed in isolation. Images are keyed by a local token rather than by the
---vim.ui.img placement id, because a placement can be deleted and recreated
---while the logical diagram continues to exist.
local M = {}

local api = vim.api
local img = vim.ui.img

local PNG_SIGNATURE = '\137PNG\r\n\26\n'

local state = {
  ---@type table<integer, Phase0ImageMeta>
  images = {},
  ns = nil,
  sync_group = nil,
  capture = nil,
  original_send = nil,
}

M.state = state

---@class Phase0ImageMeta
---@field token integer local stable identifier
---@field path string source fixture path
---@field bytes string raw PNG bytes for recreating a deleted placement
---@field buf? integer owning buffer
---@field win? integer owning window
---@field lnum? integer last known 1-indexed buffer line
---@field col? integer last known 1-indexed buffer column
---@field width? integer requested width in cells
---@field height? integer requested height in cells
---@field zindex? integer requested stacking order
---@field anchor_id? integer extmark used to track the source line
---@field placement_id? integer current vim.ui.img placement id
---@field hidden boolean whether the placement was deleted while off-screen

local next_token = 1

---Report the Neovim version and whether the image API exists.
---@return table version
---@return boolean has_api
function M.version()
  return vim.version(), type(img) == 'table' and type(img.set) == 'function'
end

---Probe terminal graphics support. This calls the private _supported() and
---blocks for up to opts.timeout milliseconds. A non-nil msg means the
---terminal answered but rejected the query payload.
---@param opts? {timeout?: integer}
---@return boolean supported
---@return string? msg
function M.supported(opts)
  if type(img) ~= 'table' or type(img.set) ~= 'function' then
    return false, 'vim.ui.img is unavailable'
  end
  if type(img._supported) ~= 'function' then
    return false, 'vim.ui.img._supported is unavailable in this build'
  end

  local ok, supported, msg = pcall(img._supported, opts or { timeout = 1000 })
  if not ok then
    return false, 'vim.ui.img._supported failed: ' .. tostring(supported)
  end
  return supported, msg
end

---Read and validate a PNG file. Raises on failure.
---@param path string
---@return string bytes
function M.read_png(path)
  local file, err = io.open(path, 'rb')
  if not file then
    error('cannot open PNG ' .. path .. ': ' .. tostring(err))
  end
  local bytes = file:read('*a')
  file:close()
  if bytes:sub(1, #PNG_SIGNATURE) ~= PNG_SIGNATURE then
    error('not a PNG file: ' .. path)
  end
  return bytes
end

---Options for M.show().
---@class Phase0ShowOpts
---@field row? integer absolute screen row
---@field col? integer absolute screen column
---@field width? integer width in cells
---@field height? integer height in cells
---@field zindex? integer stacking order
---@field buf? integer owning buffer
---@field win? integer owning window
---@field lnum? integer 1-indexed source line
---@field anchor_id? integer extmark tracking the source line

---Display a new image and register it under a local token.
---row/col are absolute terminal screen cells (1-indexed) when supplied.
---@param path string
---@param opts? Phase0ShowOpts
---@return integer token local stable identifier
function M.show(path, opts)
  opts = opts or {}
  local bytes = M.read_png(path)
  local placement_id = img.set(bytes, {
    row = opts.row,
    col = opts.col,
    width = opts.width,
    height = opts.height,
    zindex = opts.zindex,
  })

  local token = next_token
  next_token = next_token + 1
  state.images[token] = {
    token = token,
    path = path,
    bytes = bytes,
    buf = opts.buf,
    win = opts.win,
    lnum = opts.lnum,
    col = opts.col or 1,
    anchor_id = opts.anchor_id,
    width = opts.width,
    height = opts.height,
    zindex = opts.zindex,
    placement_id = placement_id,
    hidden = false,
  }
  return token
end

---Reposition or resize an existing image without retransmitting its bytes.
---@param token integer local image token
---@param opts vim.ui.img.Opts
---@return integer? placement_id
function M.move(token, opts)
  local meta = state.images[token]
  if not meta or meta.hidden or not meta.placement_id then
    return nil
  end
  return img.set(meta.placement_id, opts)
end

---Get the current options of a visible placement.
---@param token integer local image token
---@return vim.ui.img.Opts? opts
function M.get(token)
  local meta = state.images[token]
  if not meta or meta.hidden or not meta.placement_id then
    return nil
  end
  return img.get(meta.placement_id)
end

---Delete the placement and forget the local image.
---@param token integer local image token
---@return boolean found
function M.destroy(token)
  local meta = state.images[token]
  if not meta then
    return false
  end
  if not meta.hidden and meta.placement_id then
    img.del(meta.placement_id)
  end
  state.images[token] = nil
  return true
end

---Delete every image known to vim.ui.img, including other clients' images.
---@return boolean found
function M.destroy_all()
  local found = img.del(math.huge)
  state.images = {}
  return found
end

---Delete a placement while keeping its bytes and metadata for later
---recreation. Off-screen placements must be deleted: parking them below the
---last screen row makes the terminal clamp them to the bottom row.
---@param token integer local image token
---@return boolean hidden
function M.hide(token)
  local meta = state.images[token]
  if not meta or meta.hidden or not meta.placement_id then
    return false
  end
  img.del(meta.placement_id)
  meta.placement_id = nil
  meta.hidden = true
  return true
end

---Absolute 0-indexed screen offsets added to screenpos() when the transport
---targets a sub-region of the outer terminal (e.g. a tmux pane). Zero for a
---native terminal session.
M.row_offset = 0
M.col_offset = 0

---Map a buffer position to absolute terminal screen coordinates.
---
---Verified on Neovim 0.13: screenpos() already returns absolute 1-indexed
---screen cells, including the window's position in splits. Adding
---nvim_win_get_position() double-counts the offset and pushes placements past
---the right edge of the terminal. Only the transport-level pane offsets
---(M.row_offset / M.col_offset) are added here. Zeroes mean the position is
---not visible. Concealment is ignored by screenpos() and virtual-line offsets
---must be verified in a real terminal.
---@param win? integer
---@param lnum? integer 1-indexed buffer line
---@param col? integer 1-indexed buffer byte column
---@return integer? row absolute screen row (1-indexed)
---@return integer? col absolute screen column (1-indexed)
function M.screen_position(win, lnum, col)
  win = win or api.nvim_get_current_win()
  lnum = lnum or api.nvim_win_get_cursor(win)[1]
  col = col or 1

  local sp = vim.fn.screenpos(win, lnum, col)
  if not sp or not sp.row or sp.row < 1 then
    return nil
  end
  return sp.row + M.row_offset, sp.col + M.col_offset
end

---Whether lnum is inside the window's visible area.
---@param win integer
---@param lnum integer
---@return boolean
function M.is_visible(win, lnum)
  local sp = vim.fn.screenpos(win, lnum, 1)
  return type(sp) == 'table' and type(sp.row) == 'number' and sp.row >= 1
end

---Create a stable extmark anchor for a 1-indexed buffer line.
---@param buf integer
---@param lnum integer
---@return integer extmark_id
function M.create_anchor(buf, lnum)
  return api.nvim_buf_set_extmark(buf, M.namespace(), lnum - 1, 0, {})
end

---Resolve an anchor extmark to its current 1-indexed buffer line.
---@param buf integer
---@param extmark_id integer
---@return integer? lnum
function M.resolve_anchor(buf, extmark_id)
  local pos = api.nvim_buf_get_extmark_by_id(buf, M.namespace(), extmark_id, {})
  if not pos or not pos[1] then
    return nil
  end
  return pos[1] + 1
end

---Remove an anchor extmark.
---@param buf integer
---@param extmark_id integer
function M.delete_anchor(buf, extmark_id)
  api.nvim_buf_del_extmark(buf, M.namespace(), extmark_id)
end

---Place an existing image at a buffer location in a given window. Uses the
---image's anchor extmark when present, so inserted lines above the source
---are tracked correctly. Off-screen images are deleted; on re-entry their
---bytes are transmitted again.
---@param token integer local image token
---@param win integer
---@param lnum integer
---@param col? integer
---@return boolean placed
function M.place_at_buffer(token, win, lnum, col)
  local meta = state.images[token]
  if not meta then
    return false
  end

  if meta.anchor_id and meta.buf then
    local anchored = M.resolve_anchor(meta.buf, meta.anchor_id)
    if not anchored then
      return false
    end
    lnum = anchored
  end

  col = col or meta.col or 1
  ---@type integer?
  local row
  ---@type integer
  local screen_col = col
  ---@type boolean
  local on_screen = false
  if M.is_visible(win, lnum) then
    local computed_row, computed_col = M.screen_position(win, lnum, col)
    if computed_row and computed_col then
      row = computed_row
      screen_col = computed_col
      on_screen = true
    end
  end

  if not on_screen then
    if not meta.hidden then
      M.hide(token)
    end
  elseif meta.hidden then
    meta.placement_id = img.set(meta.bytes, {
      row = row,
      col = screen_col,
      width = meta.width,
      height = meta.height,
      zindex = meta.zindex,
    })
    meta.hidden = false
  else
    M.move(token, { row = row, col = screen_col })
  end

  meta.win, meta.lnum, meta.col = win, lnum, col
  return true
end

---Re-place every tracked image. Coalesce calls via vim.schedule in autocmds.
function M.sync()
  for token, meta in pairs(state.images) do
    if meta.buf and not api.nvim_buf_is_valid(meta.buf) then
      M.destroy(token)
    elseif meta.win and not api.nvim_win_is_valid(meta.win) then
      M.destroy(token)
    else
      M.place_at_buffer(token, meta.win or api.nvim_get_current_win(), meta.lnum or 1, meta.col)
    end
  end
end

---Attach scroll/resize/window lifecycle handlers for the probe.
function M.attach_sync()
  if state.sync_group then
    return
  end
  state.sync_group = api.nvim_create_augroup('Phase0ImgProbe', { clear = true })
  api.nvim_create_autocmd({
    'WinScrolled', 'WinResized', 'VimResized', 'CursorMoved', 'CursorMovedI',
    'WinClosed', 'BufWipeout', 'TabEnter',
  }, {
    group = state.sync_group,
    callback = function(ev)
      if ev.event == 'WinClosed' then
        local closed = tonumber(ev.match)
        for token, meta in pairs(state.images) do
          if meta.win == closed then
            M.destroy(token)
          end
        end
      elseif ev.event == 'BufWipeout' then
        for token, meta in pairs(state.images) do
          if meta.buf == ev.buf then
            M.destroy(token)
          end
        end
      end
      vim.schedule(function()
        M.sync()
      end)
    end,
  })
end

function M.detach_sync()
  if state.sync_group then
    api.nvim_del_augroup_by_id(state.sync_group)
    state.sync_group = nil
  end
end

---@return integer namespace
function M.namespace()
  if not state.ns then
    state.ns = api.nvim_create_namespace('Phase0ImgProbeLayout')
  end
  return state.ns
end

---Conceal a 0-indexed, inclusive buffer row range with an extmark.
---@param buf integer
---@param start_row integer
---@param end_row integer
---@return integer extmark_id
function M.conceal_range(buf, start_row, end_row)
  return api.nvim_buf_set_extmark(buf, M.namespace(), start_row, 0, {
    end_row = end_row + 1,
    end_col = 0,
    conceal = '',
  })
end

---Insert virtual lines after a 0-indexed buffer row (no buffer modification).
---@param buf integer
---@param row integer
---@param count integer
---@return integer extmark_id
function M.add_virtual_lines(buf, row, count)
  local virt_lines = {}
  for _ = 1, count do
    virt_lines[#virt_lines + 1] = { { ' ', 'Comment' } }
  end
  return api.nvim_buf_set_extmark(buf, M.namespace(), row, 0, { virt_lines = virt_lines })
end

---@param buf integer
---@param extmark_id integer
function M.remove_extmark(buf, extmark_id)
  api.nvim_buf_del_extmark(buf, M.namespace(), extmark_id)
end

---Start recording raw UI output. Pass-through is preserved so real terminals
---still display images.
function M.capture_start()
  if state.capture then
    return
  end
  state.capture = {}
  state.original_send = api.nvim_ui_send
  -- Intentional temporary monkeypatch: record raw UI output while preserving
  -- pass-through so real terminals still render the image.
  ---@diagnostic disable-next-line: duplicate-set-field
  api.nvim_ui_send = function(content)
    state.capture[#state.capture + 1] = content
    return state.original_send(content)
  end
end

---Stop recording and return captured escape sequences.
---@return table?
function M.capture_stop()
  if not state.capture then
    return nil
  end
  local captured = state.capture
  api.nvim_ui_send = state.original_send
  state.capture, state.original_send = nil, nil
  return captured
end

return M
