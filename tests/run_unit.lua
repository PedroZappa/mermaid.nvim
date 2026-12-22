---Deterministic plugin unit test runner. Run with:
---  nvim --headless --clean -u NONE -c 'luafile tests/run_unit.lua' -c 'qa!'
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':h:h')
package.path = root .. '/lua/?.lua;' .. root .. '/lua/?/init.lua;' .. package.path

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

local specs = {
  'tests/unit/config_spec.lua',
  'tests/unit/document_spec.lua',
  'tests/unit/renderer_spec.lua',
}
for _, rel in ipairs(specs) do
  local spec = assert(loadfile(root .. '/' .. rel))()
  spec(expect)
end

print(string.format('\nPlugin unit checks: %d passed, %d failed, %d total', checks - failures, failures, checks))
if failures > 0 then
  vim.cmd('cquit 1')
end
