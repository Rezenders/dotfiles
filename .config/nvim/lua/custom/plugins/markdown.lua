-- markdown configuration, explicitly initialized from init.lua.
local M = {}

function M.setup()
  vim.pack.add({
    'https://github.com/MeanderingProgrammer/render-markdown.nvim',
  })

  local function sync_images(ctx) require('custom.integrations.snacks_markdown').sync(ctx.buf) end
  require('render-markdown').setup({
    enabled = true, -- Start with rendered Markdown

    file_types = { 'markdown' },
    -- Clear fence conceal marks made before render-markdown took over the query.
    restart_highlighter = true,

    -- Snacks handles mathematical expressions
    latex = {
      enabled = false,
    },
    code = {
      -- Hiding the closing fence also hides Snacks' diagram rows below it.
      disable = { 'mermaid' },
    },
    on = {
      clear = sync_images,
      render = sync_images,
    },

    -- Keep the rendering relatively minimal
    -- heading = {
    --   sign = false,
    -- },
    --
    -- code = {
    --   sign = false,
    -- },
  })

  vim.keymap.set('n', '<leader>mp', function()
    require('render-markdown').toggle()
  end, { desc = 'Toggle Markdown rendering' })

  vim.keymap.set('n', '<leader>ms', '<cmd>RenderMarkdown preview<cr>',
    { desc = 'Markdown side-by-side preview' })
end

return M
