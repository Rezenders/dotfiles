-- Markdown and equation rendering inside the editor.
local M = {}

function M.math_enabled()
  return vim.env.KITTY_WINDOW_ID ~= nil and vim.env.TMUX == nil and vim.env.KITTY_SCROLLBACK_NVIM ~= 'true'
end

function M.setup()
  vim.pack.add { 'https://github.com/bstellato/mdrender.nvim' }
  require('mdrender').setup {
    math = { enabled = M.math_enabled() },
  }
  vim.keymap.set('n', '<leader>mp', '<cmd>MdRender toggle<cr>', { desc = 'Toggle Markdown rendering' })
end

return M
