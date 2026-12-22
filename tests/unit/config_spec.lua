---Configuration validation checks.
---@param expect fun(name: string, condition: boolean, detail?: string)
return function(expect)
  local config = require('mermaid.config')

  local defaults = config.validate({})
  expect('defaults validate', defaults.render.executable == 'mmdc' and defaults.render.debounce_ms == 300)
  expect('default alignment and mode', defaults.display.alignment == 'center' and defaults.editing.mode == 'hybrid')

  local custom = config.validate({
    render = { executable = '/usr/bin/mmdc', debounce_ms = 120, concurrency = 4 },
    display = { max_width = 80, alignment = 'left' },
  })
  expect('deep merge preserves untouched defaults',
    custom.render.theme == 'default' and custom.cache.max_size_mb == 256)
  expect('override values applied',
    custom.render.executable == '/usr/bin/mmdc' and custom.render.debounce_ms == 120
    and custom.render.concurrency == 4 and custom.display.max_width == 80
    and custom.display.alignment == 'left')

  local function rejects(opts)
    return not pcall(config.validate, opts)
  end
  expect('rejects non-table setup options', rejects('bad'))
  expect('rejects unknown top-level option', rejects({ bogus = true }))
  expect('rejects unknown nested option', rejects({ render = { bogus = 1 } }))
  expect('rejects non-table section', rejects({ render = 'mmdc' }))
  expect('rejects non-boolean enabled', rejects({ enabled = 'yes' }))
  expect('rejects empty executable', rejects({ render = { executable = '' } }))
  expect('rejects negative debounce', rejects({ render = { debounce_ms = -1 } }))
  expect('rejects fractional debounce', rejects({ render = { debounce_ms = 1.5 } }))
  expect('rejects zero concurrency', rejects({ render = { concurrency = 0 } }))
  expect('rejects invalid alignment', rejects({ display = { alignment = 'top' } }))
  expect('rejects zero max_width', rejects({ display = { max_width = 0 } }))
  expect('rejects invalid editing mode', rejects({ editing = { mode = 'split' } }))
  expect('rejects zero cache size', rejects({ cache = { max_size_mb = 0 } }))
  expect('rejects non-boolean diagnostics', rejects({ diagnostics = { enabled = 1 } }))
end
