---Real Mermaid CLI integration checks (asynchronous PNG, SVG and errors).
---@param expect fun(name: string, condition: boolean, detail?: string)
return function(expect)
  local renderer = require('mermaid.renderer')
  local backend = require('mermaid.renderer.backend')
  local config = require('mermaid.config').validate({})

  local available, reason = renderer.available('mermaid_cli', config.render.executable)
  if not available then
    print('SKIP mmdc unavailable: ' .. tostring(reason))
    return
  end
  if vim.env.PUPPETEER_EXECUTABLE_PATH == nil and vim.fn.executable('chromium') == 1 then
    vim.env.PUPPETEER_EXECUTABLE_PATH = vim.fn.exepath('chromium')
  end

  local function run(source, format)
    local result = nil
    renderer.render('mermaid_cli', {
      source = source,
      executable = config.render.executable,
      theme = config.render.theme,
      background = config.render.background,
      format = format or 'png',
    }, function(res)
      result = res
    end)
    vim.wait(30000, function()
      return result ~= nil
    end, 50)
    return result
  end

  local png = run('graph TD\n  A[Start] --> B[Done]', 'png')
  expect('mmdc renders valid PNG asynchronously',
    png ~= nil and png.ok == true and type(png.bytes) == 'string'
    and png.bytes:sub(1, #backend.PNG_SIGNATURE) == backend.PNG_SIGNATURE,
    vim.inspect(png and { ok = png.ok, error = png.error, size = png.bytes and #png.bytes }))

  local svg = run('graph LR\n  X --> Y', 'svg')
  expect('mmdc exports SVG',
    svg ~= nil and svg.ok == true and type(svg.bytes) == 'string'
    and svg.bytes:find('<svg', 1, true) ~= nil,
    vim.inspect(svg and { ok = svg.ok, error = svg.error }))

  local bad = run('graph TD\n  A -->', 'png')
  expect('invalid Mermaid syntax reports actionable error',
    bad ~= nil and bad.ok == false and type(bad.error) == 'string'
    and bad.error:find('mermaid CLI exited', 1, true) ~= nil,
    vim.inspect(bad and { ok = bad.ok, error = bad.error }))
end
