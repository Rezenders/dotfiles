-- file explorer configuration, explicitly initialized from init.lua.
local M = {}

function M.setup()
  -- vim.pack.add({
  --   {
  --     src = 'https://github.com/nvim-neo-tree/neo-tree.nvim',
  --     version = vim.version.range('3')
  --   },
  --   -- dependencies
  --   "https://github.com/nvim-lua/plenary.nvim",
  --   "https://github.com/MunifTanjim/nui.nvim",
  -- })

  vim.pack.add {
    {
      src = 'https://github.com/mikavilpas/yazi.nvim',
      version = 'main',
    },
  }
  require('yazi').setup {
    open_for_directories = false,
    change_neovim_cwd_on_close = false,
    floating_window_scaling_factor = 0.9,
    clipboard_register = '*',
    integrations = {
      grep_in_directory = 'fzf-lua',
      grep_in_selected_files = 'fzf-lua',
    },
  }
  vim.keymap.set({ 'n', 'v' }, '<leader>-', '<Cmd>Yazi<CR>', { desc = 'Yazi at current file' })
  vim.keymap.set({ 'n', 'v' }, '<leader>f-', '<Cmd>Yazi<CR>', { desc = 'Yazi at current file' })
  vim.keymap.set('n', '<leader>fy', '<Cmd>Yazi cwd<CR>', { desc = 'Yazi at working directory' })
  vim.keymap.set('n', '<leader>fY', '<Cmd>Yazi toggle<CR>', { desc = 'Yazi at last location' })

  -- vim.keymap.set('n', '\\', '<Cmd>Neotree reveal<CR>', { desc = 'NeoTree reveal', silent = true })

  -- require('neo-tree').setup {
  --   popup_border_style = 'rounded',
  --   filesystem = {
  --     window = {
  --       mappings = {
  --         ['\\'] = 'close_window',
  --         ['Y'] = function(state)
  --            local node = state.tree:get_node()
  --            local path = vim.fn.fnamemodify(node:get_id(), ':.')
  --            vim.fn.setreg('+', path)
  --            vim.notify('Copied: ' .. path)
  --         end,
  --       },
  --     },
  --   },
  --   source_selector = {
  --     winbar = true,
  --     statusline = false,
  --     content_layout = 'center',
  --     tabs_layout = 'equal',
  --     show_separator_on_edge = false,
  --
  --     sources = {
  --       { source = 'filesystem', display_name = ' 󰉓 Files ' },
  --       { source = 'buffers',    display_name = ' 󰈚 Buffers ' },
  --       { source = 'git_status', display_name = ' 󰊢 Git ' },
  --     },
  --
  --     separator = {
  --       left = ' ',
  --       right = ' ',
  --     },
  --   }
  -- }
  -- vim.api.nvim_create_autocmd('FileType', {
  --   pattern = 'neo-tree-popup',
  --   callback = function()
  --     vim.opt_local.list = false
  --     vim.opt_local.cursorline = false
  --   end,
  -- })
  -- vim.pack.add({
  --   { src = "https://github.com/antosha417/nvim-lsp-file-operations" },
  --   { src = "https://github.com/nvim-neo-tree/neo-tree.nvim" },
  -- })
  --
  -- require("lsp-file-operations").setup()
  -- -- Set global defaults for all servers
  -- vim.lsp.config("*", {
  --   capabilities = vim.tbl_deep_extend(
  --     "force",
  --     vim.lsp.protocol.make_client_capabilities(),
  --     -- ANY OTHER CAPABILITIES. e.g. for `blink.cmp`, etc.
  --     require("lsp-file-operations").default_capabilities()
  --   )
  -- })
end

return M
