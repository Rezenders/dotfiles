-- Run from the config directory: nvim --clean -l tests/snacks_markdown.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())

local enabled, pending = {}, {}
local hits, closed = 0, 0
local find = function() end
local doc = {
  find = find,
  find_visible = function(buf, cb) pending[buf] = cb end,
}
local inline = {
  new = function(buf)
    local group = vim.api.nvim_create_augroup('snacks.image.inline.' .. buf, { clear = true })
    vim.api.nvim_create_autocmd('BufWinEnter', { group = group, buffer = buf, callback = function() hits = hits + 1 end })
    return {
      imgs = {
        { opts = { type = 'math' }, close = function() closed = closed + 1 end },
        { opts = { type = 'chart' }, close = function() closed = closed + 1 end },
        { opts = { type = 'image' }, close = function() error 'Must preserve ordinary images' end },
      },
    }
  end,
}
package.loaded['snacks.image.doc'] = doc
package.loaded['snacks.image.inline'] = inline
local config
package.loaded['render-markdown'] = {
  setup = function(opts) config = opts end,
  get = function(buf) return enabled[buf] end,
}
vim.pack.add = function() end
require('custom.plugins.markdown').setup()
assert(config.restart_highlighter, 'Clear previously applied Tree-sitter fence conceal marks')
assert(vim.deep_equal(config.code.disable, { 'mermaid' }), 'Keep Mermaid fences visible without changing other code blocks')
require('custom.integrations.snacks_markdown').setup()

local buf = vim.api.nvim_get_current_buf()
vim.bo[buf].filetype = 'markdown'
enabled[buf] = true
local instance = inline.new(buf)
local other = vim.api.nvim_create_buf(false, true)
vim.bo[other].filetype = 'markdown'
enabled[other] = true
local independent = inline.new(other)
local matches
local discovered = { { type = 'math' }, { type = 'chart' }, { type = 'image' } }
local function discover(b)
  doc.find_visible(b, function(result) matches = result end)
end

discover(buf)
config.on.clear { buf = buf }
assert(closed == 0, 'A normal render clears its old marks without hiding equations or diagrams')
enabled[buf] = false
config.on.clear { buf = buf }
config.on.clear { buf = buf }
assert(closed == 2 and not instance.imgs[1] and not instance.imgs[2] and instance.imgs[3])
assert(independent.imgs[1] and independent.imgs[2], 'Do not hide previews in another buffer')
pending[buf](discovered)
assert(#matches == 1 and matches[1] == discovered[3], 'In-flight discovery must not restore hidden previews')
assert(doc.find == find, 'Explicit hover uses find and must stay available')

discover(other)
pending[other](discovered)
assert(matches == discovered)
enabled[buf] = true
config.on.render { buf = buf }
config.on.render { buf = buf }
assert(hits == 1, 'Refresh only when the preview is switched back on')
discover(buf)
pending[buf](discovered)
assert(matches == discovered)
print 'Snacks Markdown tests passed: preview sync, async results, independent buffers and hover'
