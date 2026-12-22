---Integration checks requiring real external renderers. Run with:
---  nvim --headless --clean -u NONE -c 'luafile tests/run_integration.lua' -c 'qa!'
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

local spec = assert(loadfile(root .. '/tests/integration/mmdc_spec.lua'))()
spec(expect)

print(string.format('\nIntegration checks: %d passed, %d failed, %d total', checks - failures, failures, checks))
if failures > 0 then
  vim.cmd('cquit 1')
end
