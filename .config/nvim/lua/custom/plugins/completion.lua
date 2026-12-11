-- Completion and snippets; called at the original Section 8 startup position.
local M = {}


function M.setup()
  -- [[ Snippet Engine ]]
  vim.pack.add { { src = 'https://github.com/L3MON4D3/LuaSnip', version = vim.version.range '2.*' } }
  require('luasnip').setup {
    enable_autosnippets = true,
  }

  -- `friendly-snippets` contains a variety of premade snippets.
  --    See the README about individual language/framework/plugin snippets:
  --    https://github.com/rafamadriz/friendly-snippets
  --
  vim.pack.add { 'https://github.com/rafamadriz/friendly-snippets' }
  require('luasnip.loaders.from_vscode').lazy_load()

  -- VimTeX completion source for blink.cmp
  local latex_completion = require 'custom.latex.completion'
  latex_completion.setup()

  -- [[ Autocomplete Engine ]]
  -- Blink was added in section 6 for LSP capabilities; configure it only now,
  -- after LuaSnip and the LaTeX completion source are ready.
  require('blink.cmp').setup {
    keymap = {
      -- Ctrl-Space opens, Ctrl-N/P selects, and Ctrl-Y accepts every source.
      preset = 'default',
      -- Finish filling in an expanded snippet before accepting another item with Tab.
      ['<Tab>'] = { 'snippet_forward', 'select_and_accept', 'fallback' },
    },

    cmdline = {
      keymap = {
        -- Keep the same Ctrl-Space, Ctrl-N/P, and Ctrl-Y keys on the command line.
        preset = 'cmdline',
        -- Tab confirms an open menu here too, or opens it if needed.
        ['<Tab>'] = { 'select_and_accept', 'show', 'fallback' },
      },
      -- Like Insert mode, only offer Tab acceptance when a menu is visible.
      completion = { ghost_text = { enabled = false } },
    },

    appearance = {
      -- 'mono' (default) for 'Nerd Font Mono' or 'normal' for 'Nerd Font'
      -- Adjusts spacing to ensure icons are aligned
      nerd_font_variant = 'mono',
    },

    completion = {
      -- By default, you may press `<c-space>` to show the documentation.
      -- Optionally, set `auto_show = true` to show the documentation after a delay.
      documentation = { auto_show = true, auto_show_delay_ms = 500 },
      -- Colour completion labels from LSP items with treesitter highlighting.
      menu = { draw = { treesitter = { 'lsp' } } },
    },

    -- VimTeX source for LaTeX files comes from custom.latex.completion
    sources = vim.tbl_deep_extend('error', {
      default = { 'lsp', 'path', 'snippets', 'buffer' },
      providers = {
        buffer = {
          min_keyword_length = 3, -- Keep short prefixes quiet, including manual completion.
          score_offset = -3, -- Penalize buffer words relative to LSP's default score (0).
        },
      },
    }, latex_completion.blink_sources),

    snippets = { preset = 'luasnip' },

    -- Blink.cmp includes an optional, recommended rust fuzzy matcher,
    -- which automatically downloads a prebuilt binary when enabled.
    --
    -- By default, we use the Lua implementation instead, but you may enable
    -- the rust implementation via `'prefer_rust_with_warning'`
    --
    -- See `:help blink-cmp-config-fuzzy` for more information
    fuzzy = { implementation = 'prefer_rust' },

    -- Shows a signature help window while you type arguments for a function
    signature = { enabled = true },
  }
end

return M
