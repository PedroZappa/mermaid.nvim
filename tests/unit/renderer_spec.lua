---Renderer backend interface and async mermaid_cli checks.
---@param expect fun(name: string, condition: boolean, detail?: string)
return function(expect)
  local renderer = require('mermaid.renderer')
  local backend = require('mermaid.renderer.backend')
  local cli = require('mermaid.renderer.mermaid_cli')

  local png = assert(io.open('prototypes/phase0/fixtures/phase0-48x24.png', 'rb'))
  local png_bytes = png:read('*a')
  png:close()

  expect('validates PNG signature', backend.validate_png(png_bytes) == true)
  expect('rejects missing output', backend.validate_png(nil) == false)
  expect('rejects corrupt output', backend.validate_png('not a png') == false)
  expect('validates SVG output', backend.validate_svg('<svg xmlns="x"></svg>') == true)
  expect('rejects corrupt SVG', backend.validate_svg('<html></html>') == false)
  expect('failure result carries diagnostics',
    backend.failure('broken', 'out', 'err', 2).error == 'broken'
    and backend.failure('broken', 'out', 'err', 2).stderr == 'err')

  expect('registry resolves default backend', renderer.get() == cli)
  expect('registry rejects unknown backend', not pcall(renderer.get, 'bogus'))
  local ok_missing, reason_missing = cli.available('mmdc-not-installed-xyz')
  expect('detects missing executable', ok_missing == false and reason_missing ~= nil)
  local ok_present = cli.available('sh')
  expect('detects available executable', ok_present == true)

  local args = cli.build_args('mmdc', '/tmp/in.mmd', '/tmp/out.png', 'forest', 'white', 'png')
  expect('builds argument-list command without shell',
    vim.deep_equal(args, {
      'mmdc', '-i', '/tmp/in.mmd', '-o', '/tmp/out.png', '-e', 'png', '-t', 'forest', '-b', 'white',
    }))

  local dir = vim.fn.tempname() .. '-fake-mmdc'
  vim.fn.mkdir(dir, 'p')
  local script = dir .. '/fake_mmdc.py'
  local png_fixture = vim.fn.fnamemodify(vim.fn.getcwd(), ':p') .. 'prototypes/phase0/fixtures/phase0-48x24.png'
  local file = assert(io.open(script, 'w'))
  file:write(table.concat({
    '#!/usr/bin/env python3',
    'import os, sys',
    'args = sys.argv[1:]',
    'output = args[args.index("-o") + 1]',
    'mode = os.environ.get("FAKE_MMDC_MODE", "ok")',
    'if mode == "fail":',
    '    sys.stderr.write("syntax error in mermaid source\\n")',
    '    sys.exit(1)',
    'if mode == "missing":',
    '    sys.exit(0)',
    'if mode == "corrupt":',
    '    open(output, "wb").write(b"not a png")',
    '    sys.exit(0)',
    'with open(os.environ["FAKE_MMDC_PNG"], "rb") as src:',
    '    data = src.read()',
    'with open(output, "wb") as dst:',
    '    dst.write(data)',
    '',
  }, '\n'))
  file:close()
  vim.fn.system({ 'chmod', '+x', script })

  local function run_fake(mode)
    vim.env.FAKE_MMDC_MODE = mode
    vim.env.FAKE_MMDC_PNG = png_fixture
    local result = nil
    local cancel = renderer.render('mermaid_cli', {
      source = 'graph TD\n  A --> B',
      executable = script,
      theme = 'default',
      background = 'transparent',
    }, function(res)
      result = res
    end)
    vim.wait(5000, function()
      return result ~= nil
    end, 20)
    vim.env.FAKE_MMDC_MODE = nil
    vim.env.FAKE_MMDC_PNG = nil
    return result, cancel
  end

  local ok_result, cancel = run_fake('ok')
  expect('async render returns validated PNG bytes',
    ok_result ~= nil and ok_result.ok == true and ok_result.bytes == png_bytes
    and type(cancel) == 'function',
    vim.inspect(ok_result))
  local work_dir = ok_result and ok_result.output_path
    and vim.fn.fnamemodify(ok_result.output_path, ':h') or ''
  expect('temporary working directory is cleaned on success',
    work_dir ~= '' and vim.fn.isdirectory(work_dir) == 0, work_dir)

  local fail_result = run_fake('fail')
  expect('process failure reports exit code and stderr',
    fail_result ~= nil and fail_result.ok == false and fail_result.code == 1
    and fail_result.stderr:find('syntax error', 1, true) ~= nil,
    vim.inspect(fail_result))

  local missing_result = run_fake('missing')
  expect('missing output image produces actionable error',
    missing_result ~= nil and missing_result.ok == false
    and missing_result.error:find('missing output image', 1, true) ~= nil,
    vim.inspect(missing_result))

  local corrupt_result = run_fake('corrupt')
  expect('corrupt output image is rejected',
    corrupt_result ~= nil and corrupt_result.ok == false
    and corrupt_result.error:find('invalid PNG output', 1, true) ~= nil,
    vim.inspect(corrupt_result))

  local bad_format = nil
  renderer.render('mermaid_cli', {
    source = 'graph TD', executable = script, theme = 'default', background = 'transparent',
    ---@diagnostic disable-next-line: assign-type-mismatch
    format = 'pdf',
  }, function(res)
    bad_format = res
  end)
  vim.wait(2000, function()
    return bad_format ~= nil
  end, 10)
  expect('unsupported format rejected', bad_format ~= nil and bad_format.ok == false)

  vim.fn.delete(dir, 'rf')
end
