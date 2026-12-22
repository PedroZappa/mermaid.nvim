---Deterministic Phase 0 checks. Run with:
---  nvim --headless --clean -u NONE -c 'luafile prototypes/phase0/tests/headless_api_test.lua' -c 'qa!'
---
---No terminal is attached: nvim_ui_send() is mocked by img_probe.capture_start().
---This validates API behaviour and emitted escape sequences, NOT visual layout.
local source = debug.getinfo(1, 'S').source:sub(2)
local phase0 = vim.fn.fnamemodify(source, ':h:h')
package.path = phase0 .. '/?.lua;' .. package.path

local probe = require('img_probe')
local img = vim.ui.img
local api = vim.api
local fixture = phase0 .. '/fixtures/phase0-48x24.png'

local failures, checks = 0, 0

---@param name string
---@param condition boolean
---@param detail? string
local function expect(name, condition, detail)
  checks = checks + 1
  if condition then
    print('PASS ' .. name)
  else
    failures = failures + 1
    print('FAIL ' .. name .. (detail and (' -- ' .. detail) or ''))
  end
end

---Run fn while capturing UI output, always restoring nvim_ui_send.
---@param fn fun(): any
---@return table sequences
---@return any result
local function capture(fn)
  probe.capture_start()
  local ok, result = pcall(fn)
  local sequences = probe.capture_stop() or {}
  if not ok then
    error(result)
  end
  return sequences, result
end

local bytes = probe.read_png(fixture)
expect('PNG fixture has signature', bytes:sub(1, 8) == '\137PNG\r\n\26\n')
expect('PNG fixture decodes as bytes', #bytes == 128, 'got ' .. #bytes .. ' bytes')

local version, has_api = probe.version()
expect('Neovim >= 0.13', version.major == 0 and version.minor >= 13, vim.inspect(version))
expect('vim.ui.img.set is available', has_api)

local seqs, id = capture(function()
  return img.set(bytes, { row = 3, col = 5, width = 10, height = 4, zindex = 50 })
end)
expect('set() returns an integer id', type(id) == 'number' and id == math.floor(id), tostring(id))
expect('set() emits transmit + placement', #seqs == 2, 'got ' .. #seqs .. ' sequences')
expect('transmit uses PNG format', seqs[1]:find('f=100', 1, true) ~= nil, seqs[1]:sub(1, 120))
expect('transmit is direct + quiet', seqs[1]:find('a=t', 1, true) ~= nil and seqs[1]:find('t=d', 1, true) ~= nil)
expect('transmit includes an image id', seqs[1]:find('i=%d+') ~= nil)
expect('placement moves cursor to 3;5', seqs[2]:find('\027[3;5H', 1, true) ~= nil, seqs[2])
expect('placement scales to 10x4 cells', seqs[2]:find('c=10', 1, true) ~= nil and seqs[2]:find('r=4', 1, true) ~= nil)
expect('placement sets z-index 50', seqs[2]:find('z=50', 1, true) ~= nil)
expect('placement suppresses responses', seqs[2]:find('q=2', 1, true) ~= nil)
expect('placement keeps cursor still (C=1)', seqs[2]:find('C=1', 1, true) ~= nil)

local opts = img.get(id)
expect(
  'get() returns full opts',
  opts ~= nil and opts.row == 3 and opts.col == 5 and opts.width == 10 and opts.height == 4 and opts.zindex == 50,
  vim.inspect(opts)
)
opts.row = 99
expect('get() returns a copy', img.get(id).row == 3)

local update_seqs, update_id = capture(function()
  return img.set(id, { row = 9 })
end)
expect('set(id, opts) reuses the id', update_id == id)
expect(
  'update emits only a placement',
  #update_seqs == 1 and update_seqs[1]:find('f=100', 1, true) == nil,
  'got ' .. #update_seqs
)
expect('update moves cursor to 9;5', update_seqs[1]:find('\027[9;5H', 1, true) ~= nil, update_seqs[1])
expect('update preserves other opts', img.get(id).col == 5 and img.get(id).width == 10 and img.get(id).height == 4)

local del_seqs, found = capture(function()
  return img.del(id)
end)
expect('del() reports found', found == true)
expect(
  'del() emits a=d,d=i',
  #del_seqs == 1 and del_seqs[1]:find('a=d', 1, true) ~= nil and del_seqs[1]:find('d=i', 1, true) ~= nil,
  del_seqs[1]
)
expect('get() is nil after del()', img.get(id) == nil)
expect('second del() reports not found', img.del(id) == false)

local id2 = img.set(bytes, { row = 2, col = 2 })
local all_seqs, all_found = capture(function()
  return img.del(math.huge)
end)
expect('del(math.huge) reports found', all_found == true)
expect('del(math.huge) emits d=A', #all_seqs == 1 and all_seqs[1]:find('d=A', 1, true) ~= nil, all_seqs[1])
expect('del(math.huge) clears all ids', img.get(id2) == nil)

expect('invalid id update raises', pcall(img.set, 1234567, { row = 1 }) == false)
expect('get() of unknown id is nil', img.get(1234567) == nil)
expect('del() of unknown id is false', img.del(1234567) == false)
expect('set() rejects non-bytes', pcall(img.set, {}, {}) == false)
expect('set() rejects non-table opts', pcall(img.set, 'x', 'bad') == false)

local buf = api.nvim_create_buf(false, true)
api.nvim_buf_set_lines(buf, 0, -1, false, { 'one', 'two', 'three', 'four', 'five' })
api.nvim_set_current_buf(buf)
api.nvim_win_set_cursor(0, { 3, 0 })

---Replace screenpos() with a deterministic stub and always restore it.
---All return values of fn are forwarded to the caller.
---@param fake_row integer
---@param fake_col integer
---@param fn fun(): any
---@return any ... results returned by fn
local function with_screenpos(fake_row, fake_col, fn)
  local original = vim.fn.screenpos
  -- Intentional temporary stub for deterministic coordinate arithmetic tests.
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.screenpos = function()
    return { row = fake_row, col = fake_col, endcol = fake_col, curscol = fake_col }
  end
  local results = { pcall(fn) }
  vim.fn.screenpos = original
  if not results[1] then
    error(results[2])
  end
  return unpack(results, 2)
end

local row, col = with_screenpos(4, 3, function()
  return probe.screen_position(0, 3, 2)
end)
expect('screen_position returns absolute screenpos', row == 4 and col == 3,
  string.format('row=%s col=%s', tostring(row), tostring(col)))
expect('visible screenpos reports visible', with_screenpos(4, 3, function() return probe.is_visible(0, 3) end) == true)
expect(
  'zero screenpos reports not visible',
  with_screenpos(0, 0, function() return probe.is_visible(0, 500) end) == false
)
expect(
  'offscreen screen_position returns nil',
  with_screenpos(0, 0, function() return probe.screen_position(0, 500, 1) end) == nil
)

local token = probe.show(fixture, {
  win = api.nvim_get_current_win(), lnum = 3, width = 10, height = 4,
})
local place_seqs = with_screenpos(4, 3, function()
  return capture(function()
    probe.place_at_buffer(token, api.nvim_get_current_win(), 3, 2)
  end)
end)
expect(
  'place_at_buffer emits computed row/col',
  place_seqs[1]:find('\027[' .. row .. ';' .. col .. 'H', 1, true) ~= nil,
  place_seqs[1]
)

local hide_seqs = with_screenpos(0, 0, function()
  return capture(function()
    probe.place_at_buffer(token, api.nvim_get_current_win(), 500, 1)
  end)
end)
expect('offscreen placement is deleted', #hide_seqs == 1
  and hide_seqs[1]:find('a=d', 1, true) ~= nil
  and hide_seqs[1]:find('d=i', 1, true) ~= nil, hide_seqs[1])
expect('offscreen image is marked hidden', probe.state.images[token].hidden == true)

local revive_seqs = with_screenpos(4, 3, function()
  return capture(function()
    probe.place_at_buffer(token, api.nvim_get_current_win(), 3, 2)
  end)
end)
expect('re-entry retransmits and places', #revive_seqs == 2
  and revive_seqs[1]:find('f=100', 1, true) ~= nil
  and revive_seqs[2]:find('\027[' .. row .. ';' .. col .. 'H', 1, true) ~= nil, vim.inspect(revive_seqs))
expect('re-entry clears hidden flag', probe.state.images[token].hidden == false)

-- Regression: screenpos() already includes the window offset. On a vertical
-- split, adding nvim_win_get_position() pushed the placement past the right
-- edge of the terminal, which caused T3.5 to fail repeatedly.
local left_win = api.nvim_get_current_win()
vim.cmd('vsplit')
local split_sp = vim.fn.screenpos(left_win, 3, 1)
local split_row, split_col = probe.screen_position(left_win, 3, 1)
expect('split screen_position does not double-count window offset',
  split_sp.row >= 1 and split_row == split_sp.row and split_col == split_sp.col
  and split_col <= vim.o.columns,
  string.format('win_pos=%s screenpos=%s computed=(%s,%s)',
    vim.inspect(api.nvim_win_get_position(left_win)), vim.inspect(split_sp),
    tostring(split_row), tostring(split_col)))
local split_seqs = capture(function()
  probe.place_at_buffer(token, left_win, 3, 1)
end)
expect('split placement emits exact screenpos column',
  split_seqs[1]:find('\027[' .. split_row .. ';' .. split_col .. 'H', 1, true) ~= nil,
  split_seqs[1])
api.nvim_set_current_win(left_win)
vim.cmd('only')

local anchor_buf = api.nvim_create_buf(false, true)
api.nvim_buf_set_lines(anchor_buf, 0, -1, false, { 'a', 'b', 'c' })
local anchor_id = probe.create_anchor(anchor_buf, 2)
expect('anchor resolves to its line', probe.resolve_anchor(anchor_buf, anchor_id) == 2)
api.nvim_buf_set_lines(anchor_buf, 0, 0, false, { 'inserted' })
expect('anchor follows lines inserted above', probe.resolve_anchor(anchor_buf, anchor_id) == 3)
probe.delete_anchor(anchor_buf, anchor_id)

probe.destroy(token)

local before = vim.deepcopy(api.nvim_buf_get_lines(buf, 0, -1, false))
local conceal_id = probe.conceal_range(buf, 1, 2)
local virt_id = probe.add_virtual_lines(buf, 2, 3)
local extmarks = api.nvim_buf_get_extmarks(buf, probe.namespace(), 0, -1, {})
expect('conceal + virtual lines create 2 extmarks', #extmarks == 2, vim.inspect(extmarks))
expect('layout operations do not modify buffer', vim.deep_equal(before, api.nvim_buf_get_lines(buf, 0, -1, false)))
local virt = api.nvim_buf_get_extmark_by_id(buf, probe.namespace(), virt_id, { details = true })
expect('virtual lines are attached to row 2', virt[1] == 2 and #virt[3].virt_lines == 3, vim.inspect(virt))
local conceal = api.nvim_buf_get_extmark_by_id(buf, probe.namespace(), conceal_id, { details = true })
expect('conceal extmark starts at row 1', conceal[1] == 1, vim.inspect(conceal))
expect('conceal extmark ends at row 3 (exclusive)', conceal[3].end_row == 3, vim.inspect(conceal))
probe.remove_extmark(buf, conceal_id)
probe.remove_extmark(buf, virt_id)
expect('extmarks are removable', #api.nvim_buf_get_extmarks(buf, probe.namespace(), 0, -1, {}) == 0)

-- The wizard passes its per-case fixture so the steps appear inside the demo
-- buffer in Neovim, appended below the diagrams to keep line numbers stable.
local notes_path = vim.fn.tempname() .. '.txt'
local notes_file = assert(io.open(notes_path, 'w'))
notes_file:write(table.concat({
  'CASE T9.9 — notes',
  'Tier: baseline (complexity 99)',
  'Expected: One tracked image.',
  '',
  'Manual test sequence:',
  '  1. Run :ProbeShow 3 5.',
  '  2. Run :ProbeStatus.',
  '',
  'Commands to run in this Neovim buffer:',
  '  :ProbeShow 3 5',
  '  :ProbeStatus',
  '',
  'Full procedure: docs/phase0_MANUAL.md',
  'Return with :q when done, then record the verdict in the wizard.',
  'Rerun this case: python3 scripts/phase0_wizard.py --run --only T9.9',
  '',
}, '\n'))
notes_file:close()
vim.env.MERMAID_PHASE0_CASE_FILE = notes_path
dofile(phase0 .. '/minimal_init.lua')
vim.env.MERMAID_PHASE0_CASE_FILE = nil
os.remove(notes_path)
local demo_lines = api.nvim_buf_get_lines(api.nvim_get_current_buf(), 0, -1, false)
expect('case notes preserve the first 18 demo lines',
  #demo_lines > 18
  and demo_lines[1] == '# Phase 0 demo'
  and demo_lines[5] == '```mermaid'
  and demo_lines[18] == 'Trailing paragraph below the diagrams.',
  vim.inspect(demo_lines))
expect('case notes appear inside the Neovim buffer',
  demo_lines[19] == ''
  and demo_lines[20] == '--- Wizard case steps ---'
  and demo_lines[21] == 'CASE T9.9 — notes'
  and demo_lines[#demo_lines] == 'Rerun this case: python3 scripts/phase0_wizard.py --run --only T9.9',
  vim.inspect(demo_lines))
local notes_start = 21
local command_header = vim.fn.index(demo_lines, 'Commands to run in this Neovim buffer:') + 1
expect('complete command sequence appears inside the Neovim buffer',
  command_header > notes_start
  and demo_lines[command_header + 1] == '  :ProbeShow 3 5'
  and demo_lines[command_header + 2] == '  :ProbeStatus',
  vim.inspect(vim.list_slice(demo_lines, command_header - 1, command_header + 4)))

local diag_path = '/tmp/mermaid-phase0-placement.txt'
vim.cmd('ProbeShow 3 5')
local diag_file = assert(io.open(diag_path, 'r'))
local diag_text = diag_file:read('*a')
diag_file:close()
os.remove(diag_path)
expect('fixed placement diagnostics record requested and emitted column',
  diag_text:find('requested row=3 col=5', 1, true) ~= nil
  and diag_text:find('col = 5', 1, true) ~= nil
  and diag_text:find('\\27%[3;5H', 1) ~= nil,
  diag_text)

local win_diag_path = '/tmp/mermaid-phase0-windows.txt'
vim.cmd('vsplit')
vim.cmd('ProbeWinDiag')
local win_file = assert(io.open(win_diag_path, 'r'))
local win_text = win_file:read('*a')
win_file:close()
os.remove(win_diag_path)
vim.cmd('only')
local win_count = 0
for _, line in ipairs(vim.split(win_text, '\n')) do
  if vim.startswith(line, 'win=') then
    win_count = win_count + 1
  end
end
expect('split window diagnostics record both windows and placements',
  win_count == 2
  and win_text:find('columns=', 1, true) ~= nil
  and win_text:find('screen=', 1, true) ~= nil,
  win_text)

img.del(math.huge)
print(string.format('\nPhase 0 headless checks: %d passed, %d failed, %d total', checks - failures, failures, checks))
if failures > 0 then
  vim.cmd('cquit 1')
end
