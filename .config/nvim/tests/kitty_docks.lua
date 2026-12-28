-- nvim --clean -l tests/kitty_docks.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.KITTY_WINDOW_ID = '10'
local real_exepath = vim.fn.exepath
local herdr = '/example/bin/herdr'
vim.fn.exepath = function(name) return name == 'herdr' and herdr or real_exepath(name) end
local notices = {}
vim.notify = function(message) notices[#notices + 1] = message end

local calls = {}
package.loaded['custom.runtime'] = {
  run_dock = function(args, callback, done) calls[#calls + 1] = { args = args, callback = callback, done = done } end,
}
local docks = require 'custom.kitty_docks'
docks.setup()

local function toggle() vim.fn.maparg('<leader>thl', 'n', false, true).callback() end

local function windows(tag) return vim.json.encode { { tabs = { { windows = { { id = 42, user_vars = { nvim_dock = tag } } } } } } } end

toggle()
toggle() -- only one request until the toggle settles
assert(#calls == 1 and vim.deep_equal(calls[1].args, { 'ls' }))
calls[1].callback(windows 'herdr-20') -- another editor's dock is not ours
local launch = calls[2].args
assert(launch[1] == 'launch')
for _, arg in ipairs {
  '--type=tab-dock',
  '--match=window_id:10',
  '--dock-edge=left',
  '--dock-size=40%',
  '--cwd=' .. vim.fn.getcwd(),
  '--var=nvim_dock=herdr-10',
  '--keep-focus',
  '--env=PATH=' .. vim.env.PATH,
} do
  assert(vim.list_contains(launch, arg), arg)
end
assert(vim.deep_equal(vim.list_slice(launch, #launch - 2), { herdr, '--session', 'nvim' }))
calls[2].callback ''

herdr = '' -- closing a live client doesn't require the executable on PATH
calls = {}
toggle()
calls[1].callback(windows 'herdr-10')
assert(vim.deep_equal(calls[2].args, { 'close-window', '--match=id:42' }))
calls[2].callback ''

calls = {}
toggle()
calls[1].callback '[]'
assert(#calls == 1 and notices[#notices] == 'Herdr is not on PATH')
toggle() -- a missing executable must release the busy guard
assert(#calls == 2)
calls[2].done()

for _, kind in ipairs { 'pi', 'claude', 'yazi' } do
  calls = {}
  docks.kitty_dock(kind, 'left', '25%', function() error 'must not launch an existing dock' end)
  calls[1].callback(windows(kind .. '-10'))
  if kind == 'yazi' then
    assert(vim.deep_equal(calls[2].args, { 'close-window', '--match=id:42' }))
  else
    assert(calls[2].args[1] == 'kitten' and calls[2].args[2]:match '/kitty/dock_toggle%.py$')
    assert(calls[2].args[3] == '10' and calls[2].args[4] == '42')
  end
  calls[2].callback ''
end
print 'Kitty dock mappings and lifecycle: OK'
