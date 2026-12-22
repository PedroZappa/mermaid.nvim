---Interactive Phase 0 prototype for vim.ui.img inline layout.
---
---Launch with:
---  nvim -u prototypes/phase0/minimal_init.lua
---
---All user commands are prefixed with :Probe. See prototypes/phase0/README.md
---and docs/phase0_MANUAL.md for the experiment sequence.
local here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':h')
package.path = here .. '/?.lua;' .. package.path
local probe = require('img_probe')
local tmux = require('tmux_passthrough')

local api = vim.api
local large_png = here .. '/fixtures/phase0-48x24.png'
local small_png = here .. '/fixtures/phase0-8x4.png'

---@class Phase0ProbeState
---@field last_id integer? primary local image token
---@field second_id integer? secondary local image token
---@field last_anchor integer? extmark anchoring the primary image
---@field second_anchor integer? extmark anchoring the secondary image
---@field sync_enabled boolean whether layout autocmds are attached
---@type Phase0ProbeState
local state = {
  last_id = nil,
  second_id = nil,
  last_anchor = nil,
  second_anchor = nil,
  sync_enabled = false,
}

---Create a scratch Markdown buffer with two Mermaid fenced blocks.
---The buffer is not written to disk; rendering never edits its contents.
---@return integer buffer_id
local function make_demo_buffer()
  -- Keep this buffer unnamed: it is a scratch buffer and must not create or
  -- collide with swap files.
  local buf = api.nvim_create_buf(true, false)
  api.nvim_buf_set_lines(buf, 0, -1, false, {
    '# Phase 0 demo',
    '',
    'Introductory paragraph above the first diagram.',
    '',
    '```mermaid',
    'graph TD',
    '  A[Start] --> B{Decision}',
    '  B -->|yes| C[Done]',
    '```',
    '',
    'Paragraph between diagrams.',
    '',
    '```mermaid',
    'graph LR',
    '  X --> Y',
    '```',
    '',
    'Trailing paragraph below the diagrams.',
  })
  vim.bo[buf].filetype = 'markdown'
  return buf
end

---Append wizard case notes below the demo content so the steps are visible
---inside Neovim without shifting diagram line numbers. The notes are scratch
---text in an unsaved buffer; rendering never writes to the buffer.
---@param buf integer buffer handle
---@param path string path to the per-case fixture written by the wizard
---@return boolean ok whether the notes were appended
local function append_case_notes(buf, path)
  local file, err = io.open(path, 'r')
  if not file then
    vim.notify('phase0: cannot read case notes ' .. path .. ': ' .. tostring(err), vim.log.levels.WARN)
    return false
  end
  local lines = {}
  for line in file:lines() do
    lines[#lines + 1] = line
  end
  file:close()
  local start = api.nvim_buf_line_count(buf)
  local inserted = { '', '--- Wizard case steps ---' }
  for i, line in ipairs(lines) do
    inserted[#inserted + 1] = line
  end
  api.nvim_buf_set_lines(buf, start, start, false, inserted)
  return true
end

---Run the appropriate capability probe for the active transport.
---@param timeout integer milliseconds
---@return boolean supported
---@return string? msg
local function probe_support(timeout)
  if tmux.is_installed() then
    return tmux.supported({ timeout = timeout })
  end
  return probe.supported({ timeout = timeout })
end

---Print the result of the terminal graphics capability probe.
---@return nil
local function report_support()
  local supported, msg = probe_support(1000)
  if not supported then
    vim.notify('vim.ui.img support: false — ' .. tostring(msg or 'no terminal reply'), vim.log.levels.WARN)
  elseif msg then
    vim.notify('vim.ui.img: protocol present, but capability query returned '
      .. msg .. '. Visual test required.', vim.log.levels.WARN)
  else
    local label = tmux.is_installed() and 'vim.ui.img support (tmux passthrough): true'
      or 'vim.ui.img support: true'
    vim.notify(label, vim.log.levels.INFO)
  end
end

---Collect environment, UI and raw graphics-query diagnostics.
---Writes /tmp/mermaid-phase0-diag.txt and notifies the path.
---@return nil
local function report_diagnostics()
  local lines = {}
  lines[#lines + 1] = 'TERM=' .. tostring(vim.env.TERM)
  lines[#lines + 1] = 'TERM_PROGRAM=' .. tostring(vim.env.TERM_PROGRAM)
  lines[#lines + 1] = 'TMUX=' .. tostring(vim.env.TMUX)
  lines[#lines + 1] = 'TERMINAL=' .. tostring(vim.env.TERMINAL)

  local supported, msg = probe_support(2000)
  lines[#lines + 1] = 'supported=' .. tostring(supported) .. ' msg=' .. tostring(msg)
  lines[#lines + 1] = 'tmux_passthrough=' .. tostring(tmux.is_installed())
  if tmux.is_installed() then
    local row_off, col_off = tmux.pane_offset()
    lines[#lines + 1] = 'pane_offset=' .. tostring(row_off) .. ',' .. tostring(col_off)
  end

  local uis = api.nvim_list_uis()
  lines[#lines + 1] = 'uis=' .. tostring(#uis)
  for i, ui in ipairs(uis) do
    lines[#lines + 1] = string.format('ui[%d] chan=%s stdout_tty=%s', i,
      tostring(ui.chan), tostring(ui.stdout_tty))
  end

  -- Use a valid query payload: f=24 requires 3 bytes for a 1x1 image,
  -- base64 "AAAA". Neovim's own _supported() omits the payload, which some
  -- terminals (including Ghostty) reject with EINVAL.
  local response = 'NO_RESPONSE'
  local chan = uis[1] and uis[1].chan or nil
  vim.tty.query_apc('\027_Ga=q,i=4242,s=1,v=1,f=24,t=d;AAAA\027\\',
    { timeout = 2000, chan = chan },
    function(resp)
      response = resp
      return true
    end)
  vim.wait(2200, function()
    return response ~= 'NO_RESPONSE'
  end, 50)
  lines[#lines + 1] = 'raw_apc_response=' .. vim.inspect(response)

  local path = '/tmp/mermaid-phase0-diag.txt'
  local file = assert(io.open(path, 'w'))
  file:write(table.concat(lines, '\n'), '\n')
  file:close()
  vim.notify('phase0: diagnostics written to ' .. path)
end

---Write tmux passthrough diagnostics: wrapper state, pane offsets and probe result.
---@return nil
local function report_tmux_diagnostics()
  local supported, msg, raw_response
  if tmux.is_installed() then
    local query_id
    raw_response, query_id = tmux.probe_reply({ timeout = 2000 })
    local cap_ok, cap_msg = tmux.parse_capability_response(raw_response, query_id)
    supported = true
    if not cap_ok or cap_msg then
      msg = 'capability reply unavailable through tmux ('
        .. (cap_msg or raw_response) .. '); visual verification required'
    end
  else
    supported, msg = probe_support(2000)
  end
  local row_off, col_off = tmux.pane_offset()
  probe.row_offset, probe.col_offset = row_off, col_off
  local lines = {
    'TMUX=' .. tostring(vim.env.TMUX),
    'TMUX_PANE=' .. tostring(vim.env.TMUX_PANE),
    'installed=' .. tostring(tmux.is_installed()),
    'row_offset=' .. tostring(row_off),
    'col_offset=' .. tostring(col_off),
    'probe.row_offset=' .. tostring(probe.row_offset),
    'probe.col_offset=' .. tostring(probe.col_offset),
    'columns=' .. tostring(vim.o.columns) .. ' lines=' .. tostring(vim.o.lines),
    'supported=' .. tostring(supported) .. ' msg=' .. tostring(msg),
    'raw_apc_response=' .. vim.inspect(raw_response),
  }
  local path = '/tmp/mermaid-phase0-tmux.txt'
  local file, err = io.open(path, 'w')
  if not file then
    vim.notify('phase0: cannot write tmux diagnostics: ' .. tostring(err), vim.log.levels.WARN)
    return
  end
  file:write(table.concat(lines, '\n'), '\n')
  file:close()
  vim.notify('phase0: tmux diagnostics written to ' .. path)
end

---Return the buffer line under the cursor in the current window.
---@return integer lnum 1-indexed line number
local function cursor_line()
  return api.nvim_win_get_cursor(0)[1]
end

---Write the requested coordinates, vim.ui.img opts, raw UI sequences and
---terminal dimensions for a fixed placement. Used to distinguish a Neovim
---coordinate bug from terminal-side placement behaviour.
---@param id integer placement id
---@param row integer requested row
---@param col integer requested column
---@param seqs table raw UI output captured around the placement
---@return nil
local function record_placement_diag(id, row, col, seqs)
  local path = '/tmp/mermaid-phase0-placement.txt'
  local file, err = io.open(path, 'w')
  if not file then
    vim.notify('phase0: cannot write placement diagnostics: ' .. tostring(err), vim.log.levels.WARN)
    return
  end
  file:write('requested row=' .. tostring(row) .. ' col=' .. tostring(col) .. '\n')
  file:write('columns=' .. tostring(vim.o.columns) .. ' lines=' .. tostring(vim.o.lines) .. '\n')
  file:write('opts=' .. vim.inspect(probe.get(id)) .. '\n')
  for i, seq in ipairs(seqs) do
    file:write('seq[' .. i .. ']=' .. vim.inspect(seq) .. '\n')
  end
  file:close()
  vim.notify('phase0: placement diagnostics written to ' .. path)
end

---Display the large fixture at fixed absolute screen coordinates.
---@param row integer 1-indexed screen row
---@param col integer 1-indexed screen column
---@return integer id placement id
local function show_fixed(row, col)
  local own_capture = not probe.state.capture
  if own_capture then
    probe.capture_start()
  end
  state.last_id = probe.show(large_png, {
    row = row,
    col = col,
    width = 40,
    height = 12,
    zindex = 50,
  })
  if own_capture then
    record_placement_diag(state.last_id, row, col, probe.capture_stop() or {})
  end
  return state.last_id
end

---Write anchored placement geometry and emitted sequences for diagnosing
---scroll/pane-offset misalignment (especially inside tmux passthrough).
---@param id integer placement id
---@param win integer window handle
---@param lnum integer 1-indexed anchor line
---@param seqs table captured UI output around show + move
---@return nil
local function record_anchor_diag(id, win, lnum, seqs)
  local sp = vim.fn.screenpos(win, lnum, 1)
  local computed_row, computed_col = probe.screen_position(win, lnum, 1)
  local lines = {
    'lnum=' .. tostring(lnum),
    'screenpos=' .. vim.inspect(sp),
    'row_offset=' .. tostring(probe.row_offset) .. ' col_offset=' .. tostring(probe.col_offset),
    'computed=' .. vim.inspect({ computed_row, computed_col }),
    'columns=' .. tostring(vim.o.columns) .. ' lines=' .. tostring(vim.o.lines),
    'opts=' .. vim.inspect(probe.get(id)),
  }
  for i, seq in ipairs(seqs) do
    lines[#lines + 1] = string.format('seq[%d]=%s', i, vim.inspect(seq))
  end
  local path = '/tmp/mermaid-phase0-anchor.txt'
  local file, err = io.open(path, 'w')
  if not file then
    vim.notify('phase0: cannot write anchor diagnostics: ' .. tostring(err), vim.log.levels.WARN)
    return
  end
  file:write(table.concat(lines, '\n'), '\n')
  file:close()
  vim.notify('phase0: anchor diagnostics written to ' .. path)
end

---Display the large fixture anchored to the current buffer line.
---@return integer? id placement id, or nil when positioning failed
local function show_anchored()
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  local lnum = cursor_line()
  local use_tmux_capture = tmux.is_installed() and not tmux.is_capturing()
  local own_capture = not probe.state.capture and (not tmux.is_installed() or use_tmux_capture)
  if use_tmux_capture then
    tmux.capture_start()
  elseif own_capture then
    probe.capture_start()
  end
  state.last_anchor = probe.create_anchor(buf, lnum)
  local id = probe.show(large_png, {
    buf = buf,
    win = win,
    lnum = lnum,
    anchor_id = state.last_anchor,
    width = 40,
    height = 12,
    zindex = 50,
  })
  state.last_id = id
  if not probe.place_at_buffer(id, win, lnum, 1) then
    vim.notify('phase0: cursor line is not visible', vim.log.levels.WARN)
  end
  if use_tmux_capture then
    record_anchor_diag(id, win, lnum, tmux.capture_stop() or {})
  elseif own_capture then
    record_anchor_diag(id, win, lnum, probe.capture_stop() or {})
  end
  return id
end

---Display a second, independent image in the current window.
---Used after :vsplit to verify per-window placements.
---@return integer? id placement id, or nil when positioning failed
local function show_second()
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  local lnum = cursor_line()
  state.second_anchor = probe.create_anchor(buf, lnum)
  local id = probe.show(small_png, {
    buf = buf,
    win = win,
    lnum = lnum,
    anchor_id = state.second_anchor,
    width = 16,
    height = 8,
    zindex = 60,
  })
  state.second_id = id
  if not probe.place_at_buffer(id, win, lnum, 1) then
    vim.notify('phase0: cursor line is not visible', vim.log.levels.WARN)
  end
  return id
end

---Move the primary image to a fixed screen position.
---@param row integer 1-indexed screen row
---@param col integer 1-indexed screen column
---@return boolean success
local function move_fixed(row, col)
  if not state.last_id then
    vim.notify('phase0: no image; run :ProbeShow first', vim.log.levels.WARN)
    return false
  end
  probe.move(state.last_id, { row = row, col = col })
  return true
end

---Replace the primary image with the other PNG fixture.
---The API has no byte-replacement operation, so the old placement is deleted
---and a new one is created. Observe whether this flickers.
---@return integer? id new placement id
local function replace_primary()
  if not state.last_id then
    vim.notify('phase0: no image; run :ProbeShow first', vim.log.levels.WARN)
    return nil
  end
  -- assert() both documents and enforces the invariant checked above.
  local old = assert(state.last_id)
  local opts = probe.get(old) or {}
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  local lnum = cursor_line()
  probe.destroy(old)
  if state.last_anchor then
    probe.delete_anchor(buf, state.last_anchor)
  end
  state.last_anchor = probe.create_anchor(buf, lnum)
  state.last_id = probe.show(small_png, {
    buf = buf,
    win = win,
    lnum = lnum,
    anchor_id = state.last_anchor,
    width = opts.width or 40,
    height = opts.height or 12,
    zindex = opts.zindex or 50,
  })
  probe.place_at_buffer(state.last_id, win, lnum, 1)
  return state.last_id
end

---Find the Mermaid fenced block containing or immediately before a line.
---@param lines string[] buffer lines
---@param lnum integer 1-indexed cursor line
---@return integer? start_row 0-indexed opening fence row
---@return integer? end_row 0-indexed closing fence row
local function find_mermaid_block(lines, lnum)
  local start
  for i = math.min(lnum, #lines), 1, -1 do
    local line = lines[i]
    if line:match('^%s*```%s*mermaid') or line:match('^%s*~~~%s*mermaid') then
      start = i
      break
    end
  end
  if not start then
    return nil, nil
  end
  for i = start + 1, #lines do
    local line = lines[i]
    if line:match('^%s*```%s*$') or line:match('^%s*~~~%s*$') then
      return start - 1, i - 1
    end
  end
  return start - 1, #lines - 1
end

---Conceal the Mermaid fenced block containing the cursor.
---@return integer? extmark id
local function conceal_near_cursor()
  local buf = api.nvim_get_current_buf()
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local start_row, end_row = find_mermaid_block(lines, cursor_line())
  if not start_row or not end_row then
    vim.notify('phase0: no Mermaid fence found above the cursor', vim.log.levels.WARN)
    return nil
  end
  local id = probe.conceal_range(buf, start_row, end_row)
  vim.notify(string.format('phase0: concealed rows %d-%d (0-indexed)', start_row, end_row))
  return id
end

---Insert virtual lines after the cursor line to reserve image space.
---@param count integer number of blank virtual lines
---@return integer? extmark id
local function reserve_space(count)
  local buf = api.nvim_get_current_buf()
  local id = probe.add_virtual_lines(buf, cursor_line() - 1, count)
  vim.notify('phase0: added ' .. count .. ' virtual lines')
  return id
end

---Write captured UI escape sequences to /tmp/mermaid-phase0-capture.txt.
---The demo buffer stays current so screen-anchored images do not appear over a
---replacement scratch buffer.
---@return nil
local function dump_capture()
  local sequences = tmux.is_installed() and tmux.is_capturing()
    and tmux.capture_stop() or probe.capture_stop()
  if not sequences then
    vim.notify('phase0: capture is not active', vim.log.levels.WARN)
    return
  end
  local lines = {}
  for i, sequence in ipairs(sequences) do
    lines[#lines + 1] = string.format('%02d: %s', i, vim.inspect(sequence))
  end
  local path = '/tmp/mermaid-phase0-capture.txt'
  local file, err = io.open(path, 'w')
  if not file then
    vim.notify('phase0: cannot write capture: ' .. tostring(err), vim.log.levels.WARN)
    return
  end
  file:write(table.concat(lines, '\n'), '\n')
  file:close()
  vim.notify('phase0: ' .. #lines .. ' capture sequences written to ' .. path)
end

---Print tracked image ids and their current options.
---@return nil
local function report_status()
  local lines = {}
  for token, meta in pairs(probe.state.images) do
    lines[#lines + 1] = string.format('token=%s path=%s win=%s lnum=%s hidden=%s opts=%s',
      tostring(token), vim.fn.fnamemodify(meta.path or '', ':t'), tostring(meta.win),
      tostring(meta.lnum), tostring(meta.hidden), vim.inspect(probe.get(token)))
  end
  if #lines == 0 then
    lines[1] = 'no tracked images'
  end
  vim.notify(table.concat(lines, '\n'))
end

---Write window geometry and tracked image placements for diagnosing split
---misalignment. Captures absolute screen coordinates computed from screenpos()
---plus window positions while the split is still open.
---@return nil
local function report_window_diag()
  local lines = {
    'columns=' .. tostring(vim.o.columns) .. ' lines=' .. tostring(vim.o.lines),
  }
  for _, win in ipairs(api.nvim_list_wins()) do
    local pos = api.nvim_win_get_position(win)
    lines[#lines + 1] = string.format('win=%d pos=%s width=%d height=%d buf=%d',
      win, vim.inspect(pos), api.nvim_win_get_width(win), api.nvim_win_get_height(win),
      api.nvim_win_get_buf(win))
  end
  for token, meta in pairs(probe.state.images) do
    local screen = meta.win and meta.lnum
      and probe.screen_position(meta.win, meta.lnum, meta.col or 1) or nil
    lines[#lines + 1] = string.format(
      'token=%d win=%s lnum=%s col=%s hidden=%s screen=%s opts=%s',
      token, tostring(meta.win), tostring(meta.lnum), tostring(meta.col),
      tostring(meta.hidden), vim.inspect(screen), vim.inspect(probe.get(token)))
  end
  local path = '/tmp/mermaid-phase0-windows.txt'
  local file, err = io.open(path, 'w')
  if not file then
    vim.notify('phase0: cannot write window diagnostics: ' .. tostring(err), vim.log.levels.WARN)
    return
  end
  file:write(table.concat(lines, '\n'), '\n')
  file:close()
  vim.notify('phase0: window diagnostics written to ' .. path)
end

---Register a user command with a fixed callback.
---@param name string command name without the Probe prefix
---@param description string help text
---@param callback fun(args: table) command implementation
---@return nil
local function command(name, description, callback)
  api.nvim_create_user_command('Probe' .. name, callback, { desc = description, nargs = '*' })
end

local tmux_ok, tmux_reason = tmux.install()
if tmux_ok then
  probe.row_offset, probe.col_offset = tmux.pane_offset()
elseif vim.env.TMUX then
  vim.notify('phase0: tmux passthrough unavailable — ' .. tostring(tmux_reason), vim.log.levels.WARN)
end

report_support()
vim.opt.conceallevel = 2
vim.opt.concealcursor = ''
vim.opt.number = true
vim.opt.relativenumber = false
api.nvim_set_current_buf(make_demo_buffer())
local case_file = vim.env.MERMAID_PHASE0_CASE_FILE
if case_file and case_file ~= '' then
  if append_case_notes(api.nvim_get_current_buf(), case_file) then
    vim.notify('phase0: case steps appended below the diagrams (press G to read)')
  end
end

command('Support', 'Check terminal graphics capability', function()
  report_support()
end)
command('Diag', 'Write terminal/UI/raw-query diagnostics to /tmp/mermaid-phase0-diag.txt', function()
  report_diagnostics()
end)
command('Show', 'Show image at absolute screen row/col (args: row col)', function(args)
  local row = tonumber(args.args:match('^%s*(%d+)')) or 3
  local col = tonumber(args.args:match('%d+%s+(%d+)')) or 5
  show_fixed(row, col)
end)
command('ShowAt', 'Anchor the image at the cursor buffer line', function()
  show_anchored()
end)
command('ShowSecond', 'Anchor a second image in the current window', function()
  show_second()
end)
command('Move', 'Move primary image to screen row/col (args: row col)', function(args)
  local row = tonumber(args.args:match('^%s*(%d+)')) or 4
  local col = tonumber(args.args:match('%d+%s+(%d+)')) or 5
  move_fixed(row, col)
end)
command('Replace', 'Replace image bytes via delete + create', function()
  replace_primary()
end)
command('Destroy', 'Delete the primary image', function()
  if state.last_id and probe.destroy(state.last_id) then
    state.last_id = nil
  end
  local buf = api.nvim_get_current_buf()
  if state.last_anchor then
    pcall(probe.delete_anchor, buf, state.last_anchor)
    state.last_anchor = nil
  end
end)
command('DestroyAll', 'Delete every image and clear tracker state', function()
  state.last_id, state.second_id = nil, nil
  state.last_anchor, state.second_anchor = nil, nil
  probe.destroy_all()
end)
command('Sync', 'Toggle scroll/resize/window attachment handlers', function()
  if state.sync_enabled then
    probe.detach_sync()
    state.sync_enabled = false
  else
    probe.attach_sync()
    state.sync_enabled = true
  end
  vim.notify('phase0: sync ' .. (state.sync_enabled and 'enabled' or 'disabled'))
end)
command('Conceal', 'Conceal the Mermaid block near the cursor', function()
  conceal_near_cursor()
end)
command('VirtLines', 'Add blank virtual lines after the cursor (arg: count)', function(args)
  reserve_space(tonumber(args.args) or 3)
end)
command('Capture', 'Start recording actual nvim_ui_send output', function()
  if tmux.is_installed() then
    tmux.capture_start()
  else
    probe.capture_start()
  end
  vim.notify('phase0: capture started; run :ProbeDump to write the file')
end)
command('CaptureStop', 'Stop recording nvim_ui_send output', function()
  if tmux.is_installed() then
    tmux.capture_stop()
  else
    probe.capture_stop()
  end
  vim.notify('phase0: capture stopped (discarded; use :ProbeDump to keep it)')
end)
command('Dump', 'Dump captured escape sequences to a scratch buffer', function()
  dump_capture()
end)
command('Status', 'Print tracked images and options', function()
  report_status()
end)
command('WinDiag', 'Write window geometry and image placements to /tmp/mermaid-phase0-windows.txt', function()
  report_window_diag()
end)
command('TmuxDiag', 'Write tmux passthrough diagnostics to /tmp/mermaid-phase0-tmux.txt', function()
  report_tmux_diagnostics()
end)
