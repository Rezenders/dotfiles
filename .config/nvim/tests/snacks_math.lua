-- Run from the config directory: nvim --clean -l tests/snacks_math.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())

local calls = 0
local windows = { vim.api.nvim_get_current_win() }
local placeholders = true
local stock_fallback = false
local placement = {
  state = function(p)
    calls = calls + 1
    return { wins = windows, loc = { 1, p.opts.range[2], width = 99, height = 2 } }
  end,
  render_grid = function(p, loc)
    local first = { { 'row one', 'MathImage' } }
    local second = { { 'row two', 'MathImage' } }
    if stock_fallback then
      p:_render { { virt_text = { { 'anchor' } }, virt_lines = { first, second } } }
    else
      local marks = { { virt_text = first } }
      if loc.height == 2 then marks[2] = { virt_lines = { { { 'old padding' }, second[1] } } } end
      p:_render(marks)
    end
  end,
}
package.loaded['snacks.image.placement'] = placement
package.loaded['snacks.image.terminal'] = {
  env = function() return { placeholders = placeholders } end,
  size = function() return { cell_width = 8, cell_height = 16, scale = 1 } end,
}
local math_placement = require 'custom.integrations.snacks_math'
math_placement.setup()
local wrapped = placement.state
math_placement.setup()
assert(placement.state == wrapped, 'Do not wrap twice')

local p = {
  buf = vim.api.nvim_get_current_buf(),
  opts = { inline = true, type = 'math' },
  img = { info = { dpi = { width = 96, height = 96 }, size = { width = 32, height = 15 } } },
}
vim.bo.filetype = 'markdown'
local function check(text, width, height, prefix, suffix)
  prefix = prefix or 'Text '
  suffix = suffix or ' after'
  vim.api.nvim_buf_set_lines(p.buf, 0, -1, false, { prefix .. text .. suffix })
  p.opts.range = { 1, #prefix, 1, #prefix + #text }
  local before = calls
  local loc = placement.state(p).loc
  assert(calls == before + 1 and loc[2] == #prefix)
  assert(loc.width == width and loc.height == height, vim.inspect(loc))
  return loc
end

check('$D(q)$', 4, 1)
p.img.info.size = { width = 96, height = 17 }
check('$D(q) \\cup D \\cup A$', 11, 1) -- 12 columns scaled by 16/17, not halved.
check('$$D(q)$$', 99, 2)
check('$$D(q)$$', 99, 2, '- ', ' after')
check('$$D(q)$$', 99, 2, '  ', '')
check('\\(D(q)\\)', 99, 2)
p.opts.inline = false
check('$D(q)$', 99, 2) -- hover
p.opts.inline, p.opts.type = true, 'image'
check('$D(q)$', 99, 2)
p.opts.type = 'math'
vim.bo.filetype = 'tex'
check('$D(q)$', 99, 2)
vim.bo.filetype = 'markdown'
placeholders = false
check('$D(q)$', 99, 2)
placeholders = true
p.img.info.dpi.width = 0
check('$D(q)$', 99, 2)
p.img.info.dpi.width = 96
p.opts.max_width = 7
check('$D(q)$', 7, 1)
p.opts.max_width = nil

vim.bo.tabstop = 4
local marks
p.opts.conceal = true
p._render = function(_, rendered) marks = rendered end
local bullet = check('$$D(q)$$', 12, 1, '\t- ', '')
assert(bullet.math_bullet_indent == 6)
placement.render_grid(p, bullet)
assert(#marks == 1 and #marks[1].virt_lines == 1)
assert(marks[1].col == 3 and marks[1].conceal == '' and not marks[1].virt_text)
assert(vim.deep_equal(marks[1].virt_lines[1], { { string.rep(' ', 6) }, { 'row one', 'MathImage' } }))
p.img.info.size.height = 32
bullet = check('$$D(q)$$', 12, 2, '\t- ', '  ')
for _, fallback in ipairs { false, true } do
  stock_fallback = fallback
  placement.render_grid(p, bullet)
  assert(#marks == 1 and #marks[1].virt_lines == 2)
  assert(marks[1].virt_lines[1][2][1] == 'row one' and marks[1].virt_lines[2][2][1] == 'row two')
end
p.img.info.size.height = 17

vim.cmd 'vsplit'
local narrow = vim.api.nvim_get_current_win()
windows[#windows + 1] = narrow
vim.api.nvim_win_set_width(narrow, 10)
vim.wo.number, vim.wo.numberwidth = true, 4
vim.cmd 'redraw'
local view = vim.fn.getwininfo(narrow)[1]
assert(view.textoff > 0 and view.width - view.textoff < 11)
check('$D(q)$', view.width - view.textoff, 1)
local narrowed = check('$$D(q)$$', view.width - view.textoff - 2, 1, '- ', '')
assert(narrowed.math_bullet_indent == 2)
print 'Snacks math tests passed: inline sizing, bullet display rows, narrowest text width, and unchanged hover/images'
