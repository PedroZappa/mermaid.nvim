---Load mermaid.nvim when it is on the runtimepath.
if vim.g.loaded_mermaid then
  return
end
vim.g.loaded_mermaid = 1

require('mermaid')
