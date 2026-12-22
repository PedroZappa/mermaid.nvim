---Markdown Mermaid block discovery checks.
---@param expect fun(name: string, condition: boolean, detail?: string)
return function(expect)
  local document = require('mermaid.document')
  local scanner = document.scanner
  local ranges = document.ranges

  local function ids(blocks)
    return vim.tbl_map(function(b)
      return b.id
    end, blocks)
  end

  local simple = {
    '# Title',
    '',
    '```mermaid',
    'graph TD',
    '  A --> B',
    '```',
    '',
    'Text outside fences: mermaid',
  }
  local found = scanner.scan(simple)
  expect('detects one backtick mermaid block', #found == 1 and found[1].start_row == 2 and found[1].end_row == 5)
  expect('excludes fence lines from source',
    #found[1].source == 2 and found[1].source[1] == 'graph TD' and not found[1].incomplete)
  expect('plain mermaid text outside fences is ignored', #found == 1)
  expect('content hash is stable', found[1].hash == ranges.content_hash({ 'graph TD', '  A --> B' }))

  local inserted = vim.deepcopy(simple)
  table.insert(inserted, 1, 'Inserted line')
  local after_insert = document.find(0, inserted)
  expect('identity independent of line number',
    #after_insert == 1 and after_insert[1].start_row == 3
    and after_insert[1].id:sub(1, 12) == found[1].hash:sub(1, 12))

  local mixed = {
    '~~~mermaid title="Flow"',
    'graph LR',
    '  X --> Y',
    '~~~~',
    '',
    '```python',
    'print("mermaid")',
    '```',
    '',
    '````mermaid',
    '```',
    'sequenceDiagram',
    '  A->>B: Hi',
    '````',
  }
  local multi = document.find(0, mixed)
  expect('detects tilde fences with metadata and variable lengths', #multi == 2)
  expect('tilde block uses its own content',
    multi[1].fence_char == '~' and multi[1].fence_len == 3 and #multi[1].source == 2)
  expect('non-mermaid fenced block ignored', multi[2].start_row == 9 and multi[2].fence_len == 4)
  expect('shorter inner backticks do not close a 4-backtick fence', #multi[2].source == 3)
  expect('distinct stable ids for multiple diagrams', #ids(multi) == 2 and multi[1].id ~= multi[2].id)

  local incomplete = {
    '```mermaid',
    'flowchart TD',
    '  A --> B',
  }
  local partial = scanner.scan(incomplete)
  expect('incomplete block tracked during editing',
    #partial == 1 and partial[1].incomplete == true and partial[1].end_row == 2 and #partial[1].source == 2)

  local empty = { '```mermaid', '```' }
  local empty_block = scanner.scan(empty)
  expect('empty block tracked', #empty_block == 1 and #empty_block[1].source == 0)

  local indented = {
    '   ```mermaid',
    '   graph TD',
    '   ```',
    '    ```mermaid',
    '    graph TD',
    '    ```',
  }
  local indent_blocks = scanner.scan(indented)
  expect('up to 3 leading spaces accepted, 4 spaces rejected', #indent_blocks == 1 and indent_blocks[1].start_row == 0)

  local wrong_close = {
    '```mermaid',
    'graph TD',
    '~~~',
    '  A --> B',
    '```',
  }
  local wrong = scanner.scan(wrong_close)
  expect('different fence char does not close a backtick block',
    #wrong == 1 and wrong[1].end_row == 4 and #wrong[1].source == 3)

  expect('range containment checks inclusive bounds',
    ranges.range_contains({ start_row = 2, end_row = 5 }, 2)
    and ranges.range_contains({ start_row = 2, end_row = 5 }, 5)
    and not ranges.range_contains({ start_row = 2, end_row = 5 }, 6))

  expect('document.find falls back cleanly without parser', #document.find(0, simple) == 1)
end
