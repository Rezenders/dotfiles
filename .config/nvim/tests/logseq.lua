-- Run from the config directory: nvim --clean -l tests/logseq.lua
-- Uses the installed markdown parser. Does not access real notes or Logseq.
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.opt.runtimepath:append(vim.fn.stdpath 'data' .. '/site')
local graph = require 'custom.integrations.logseq.graph'
local outline = require 'custom.integrations.logseq.outline'
local queries = require 'custom.integrations.logseq.query'
local logseq = require 'custom.integrations.logseq'
local root = vim.fn.tempname()
local api = vim.api

local function write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  vim.fn.writefile(lines or { '# fixture' }, path)
  return path
end

local function edit(path)
  vim.cmd.edit { args = { path } }
  vim.bo.filetype = 'markdown'
  return api.nvim_get_current_buf()
end

local function extmarks(buf, kind) return api.nvim_buf_get_extmarks(buf, api.nvim_get_namespaces()['custom.logseq.' .. kind], 0, -1, { details = true }) end

local function rendered(buf)
  local lines = {}
  for _, mark in ipairs(extmarks(buf, 'results')) do
    for _, line in ipairs(mark[4].virt_lines) do
      lines[#lines + 1] = line[1][1]
    end
  end
  return table.concat(lines, '\n')
end

local function follow(row, word, refresh)
  local value = api.nvim_buf_get_lines(0, row - 1, row, false)[1]
  local col = assert(value:find(word, 1, true))
  api.nvim_win_set_cursor(0, { row, col - 1 })
  if refresh then return vim.cmd.LogseqQueryRefresh() end
  local lhs = (vim.g.mapleader or '\\') .. 'go'
  local map = vim.fn.maparg(lhs, 'n', false, true)
  assert(map.buffer == 1 and map.callback, 'missing buffer-local follow mapping')
  map.callback()
end

local function run()
  local note_lines = {
    '# Notes',
    '\t- {{namespace [[Rock]] }}',
    '    - {{namespace TideWise/Bravo}}',
    '    - [[Rock]]',
    '    - [[TideWise/Bravo]]',
    '    - [[Logseq]]',
    '    - {{query (todo NOW)}}',
    '    1. ```md',
    '        {{namespace Rock}}',
    '      ```',
    '    - {{namespace Empty}}',
  }
  local rock = write(root .. '/pages/Rock.md')
  local tests = write(root .. '/pages/Rock___Tests.md')
  write(root .. '/pages/Rocket___NotRock.md')
  write(root .. '/pages/Rock___Parent___Child.md')
  local bravo = write(root .. '/pages/TideWise___Bravo.md', {
    '## Pose data flow',
    '\t- [workspace](file:///missing/workspace.rb)',
    '    - [profile](/missing/profile.rb)',
    '        - ```ruby',
    '            use_profile(',
    '                "example"',
    '            )',
    '          ```',
  })
  write(root .. '/pages/TideWise___Bravo___ThrusterAllocation.md')
  local pdf = write(root .. '/local file.pdf')
  local ruby = write(root .. '/local %bar|file.rb')
  note_lines[12] = ('- ![PDF](file://%s)'):format(pdf)
  note_lines[13] = ('- [Ruby](%s)'):format(ruby)
  note_lines[14] = '- [Missing](file:///missing/example.pdf)'
  local note = write(root .. '/journals/2026_12_20.md', note_lines)
  local outside = write(root .. '-outside/outside.md', { '{{namespace Rock}}' })
  write(root .. '-outside/.nvim-logseq-root', {})
  write(root .. '-outside/pages/Rock___Outside.md')

  local index = assert(graph.scan(root))
  local namespace = assert(graph.namespace(index, 'ROCK'))
  assert(vim.deep_equal(vim.tbl_map(function(item) return item.name end, namespace.choices), { 'Rock/Parent/Child', 'Rock/Tests' }))
  assert(namespace.rows[1].label == 'Parent' and not namespace.rows[1].path and namespace.rows[2].depth == 2)
  assert(#assert(graph.namespace(index, 'Empty')).choices == 0)
  assert(assert(graph.macro '  - {{namespace [[Rock]] }}').value == 'Rock')
  assert(assert(graph.macro '{{namespace [[Rock}}').error)
  assert(not graph.macro 'Example: {{namespace Rock}}')
  assert(not graph.inside(root, outside))
  assert(graph.local_path('file://' .. pdf:gsub(' ', '%%20')) == pdf)
  assert(select(2, graph.local_path 'file://not-local/some.pdf'))
  assert(select(2, graph.local_path 'file:///bad%00path'))
  assert(graph.links('x <file:///some path.pdf>')[1].value == '/some path.pdf')
  assert(graph.links('  - file:///some path.pdf')[1].value == '/some path.pdf')
  assert(graph.links('![x](file:///some (path).pdf)')[1].value == '/some (path).pdf')
  assert(graph.links('[PDF](</tmp/a report.pdf> "description")')[1].value == '/tmp/a report.pdf')
  assert(outline.scan(vim.fn.readfile(bravo)).blocks[1], 'Markdown parser missing or Bravo fixture not recognized')
  local literal = outline.scan { '# Heading', '    - literal comment', '    - second line of code' }
  assert(#literal.bullets == 0 and #literal.blocks == 0)
  local nested_literal = outline.scan { '# Heading', '    - [[Rock]]', '', '          [[Literal]]', '    - [[Second]]' }
  assert(#nested_literal.bullets == 2 and #nested_literal.links == 2, 'literal nested code was decorated')

  local notifications, selection, opened, requests = {}, nil, nil, {}
  vim.notify = function(s) notifications[#notifications + 1] = s end
  vim.ui.open = function(path) opened = path end
  vim.ui.select = function(entries, _, accept) selection = { entries = entries, accept = accept } end
  vim.env.LOGSEQ_API_TOKEN = 'mock-token'
  local function post(port, token, method, args, callback)
    assert(port == 12315 and token == 'mock-token')
    requests[#requests + 1] = { method = method, args = args, reply = callback }
  end
  queries.run({ enabled = false }, '(todo NOW)', function(_, err) assert(err:find 'disabled') end)
  logseq.setup { root = root, query_enabled = true, display_limit = 1, query_result_cap = 2, query_post = post }
  local buf = edit(note)
  local initial_tick = api.nvim_buf_get_changedtick(buf)
  local initial_windows = #api.nvim_list_wins()
  local marks = extmarks(buf, 'results')
  assert(#marks == 4, vim.inspect(marks))
  assert(rendered(buf):find('… 2 more (use <leader>go)', 1, true) and not rendered(buf):find('Tests', 1, true))
  assert(rendered(buf):find('ThrusterAllocation', 1, true))
  assert(rendered(buf):find('No pages in namespace: Empty', 1, true))
  assert(#requests == 0, 'queries must not run automatically')
  assert(api.nvim_buf_get_changedtick(buf) == initial_tick and not vim.bo[buf].modified)
  assert(vim.deep_equal(vim.fn.readfile(note), note_lines) and #api.nvim_list_wins() == initial_windows)

  follow(2, 'Rock')
  assert(#selection.entries == 2)
  selection.accept(selection.entries[2])
  assert(api.nvim_buf_get_name(0) == tests)
  edit(note)
  follow(4, 'Rock')
  assert(api.nvim_buf_get_name(0) == rock)
  edit(note)
  local parse = vim.treesitter.get_string_parser
  vim.treesitter.get_string_parser = function() error 'Markdown parser not installed yet' end
  follow(5, 'Bravo')
  assert(api.nvim_buf_get_name(0) == bravo and #extmarks(api.nvim_get_current_buf(), 'outline') == 0)
  vim.treesitter.get_string_parser = parse
  vim.cmd.LogseqRefresh()
  assert(#extmarks(api.nvim_get_current_buf(), 'outline') > 0)
  assert(not vim.bo.modified)
  edit(note)
  follow(6, 'Logseq')
  assert(notifications[#notifications]:find('No Logseq page file for: Logseq', 1, true))
  follow(12, 'PDF')
  assert(opened == pdf, 'truncated PDF path')
  follow(13, 'Ruby')
  assert(api.nvim_buf_get_name(0) == ruby)
  edit(note)
  follow(14, 'Missing')
  assert(notifications[#notifications]:find('File not found:', 1, true))
  follow(9, 'Rock')
  assert(notifications[#notifications]:find('No Logseq link', 1, true))
  assert(#api.nvim_list_wins() == initial_windows)

  write(root .. '/pages/Rock___Added.md')
  vim.cmd.LogseqRefresh()
  assert(rendered(buf):find('Added', 1, true))
  vim.cmd.LogseqRenderToggle()
  assert(#extmarks(buf, 'results') == 0)
  vim.cmd.LogseqRenderToggle()
  assert(rendered(buf):find('Added', 1, true))
  assert(vim.fn.delete(root .. '/pages/Rock___Added.md') == 0)
  vim.cmd.LogseqRefresh()
  assert(not rendered(buf):find('Added', 1, true))
  assert(not vim.bo.modified)

  follow(7, 'todo')
  follow(7, 'todo') -- A second keypress must not start a duplicate in-flight request.
  assert(#requests == 1)
  assert(requests[1].method == 'logseq.App.getCurrentGraph' and #requests[1].args == 0)
  requests[1].reply { path = root }
  assert(requests[2].method == 'logseq.DB.q' and vim.deep_equal(requests[2].args, { '(todo NOW)' }))
  requests[2].reply {
    { content = 'First\nblock', page = { name = 'rock' } },
    { content = 'Second block', page = { name = 'rock/tests' } },
    { content = 'Third block', page = { name = 'tidewise/bravo' } },
  }
  requests[3].reply { path = root }
  assert(rendered(buf):find('First block', 1, true) and not rendered(buf):find('Second block', 1, true))
  assert(rendered(buf):find('… 2 more results', 1, true))
  follow(7, 'todo')
  assert(#requests == 4 and requests[4].method == 'logseq.App.getCurrentGraph')
  requests[4].reply { path = root }
  assert(#selection.entries == 2 and selection.entries[1].path == rock and selection.entries[2].path == tests)
  local cached_selection = selection
  cached_selection.accept(cached_selection.entries[1])
  assert(#requests == 5 and api.nvim_get_current_buf() == buf)
  requests[5].reply { path = root }
  assert(api.nvim_buf_get_name(0) == rock)
  edit(note)
  follow(7, 'todo', true)
  requests[6].reply { path = root }
  requests[7].reply { { content = 'discarded result', page = { name = 'rock' } } }
  requests[8].reply { path = root .. '-outside' }
  assert(not rendered(buf):find('discarded result', 1, true))
  assert(rendered(buf):find('active Logseq graph', 1, true))
  cached_selection.accept(cached_selection.entries[1])
  assert(#requests == 8 and api.nvim_get_current_buf() == buf, 'stale picker accepted a cached target')

  follow(7, 'todo')
  api.nvim_buf_set_lines(buf, 6, 7, false, { '    - {{query (todo LATER)}}' })
  requests[9].reply { path = root }
  assert(#requests == 9, 'stale query reached the API')
  api.nvim_exec_autocmds('TextChanged', { buffer = buf })
  assert(vim.wait(600, function() return rendered(buf):find('Run query', 1, true) ~= nil end))
  assert(vim.bo[buf].modified and vim.deep_equal(vim.fn.readfile(note), note_lines))
  vim.cmd.undo()
  assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), note_lines))

  local other = edit(outside)
  assert(#extmarks(other, 'results') == 0 and vim.fn.exists ':LogseqRefresh' == 0)
  assert(vim.fn.maparg((vim.g.mapleader or '\\') .. 'go', 'n') == '')
  edit(note)
  follow(7, 'todo')
  vim.cmd.bwipeout()
  requests[10].reply { path = root }
  assert(#requests == 10, 'closed buffer query reached the API')

  local config = { enabled = true, root = root, port = 12315, cap = 1, post = post }
  local capped
  queries.run(config, '(todo NOW)', function(value, err)
    assert(not err, err)
    capped = value
  end)
  requests[11].reply { path = root }
  requests[12].reply { { content = string.rep('A', 180) }, { content = 'second' } }
  requests[13].reply { path = root }
  assert(capped.remaining == 1 and #capped.rows == 1 and vim.fn.strchars(capped.rows[1].label) == 161)
  local failure
  queries.run(config, '(todo NOW)', function(_, err) failure = err end)
  requests[14].reply { path = root }
  requests[15].reply { error = 'mock malformed result' }
  assert(failure == 'Unexpected Logseq query results')

  local parsed_blocks = graph.query_blocks({
    '```md',
    '#+BEGIN_QUERY',
    '{:query [:find ?b :where [?b :block/marker "DOING"]]}',
    '#+END_QUERY',
    '```',
    '- #+BEGIN_QUERY',
    '  ; comment',
    '  {:title "Tasks"',
    '   :query [:find (pull ?b [*]) :in $ ?d ?s ?p :where [?b :block/marker "TODO"]]',
    '   :inputs [:+7d "ok" :current-page]}',
    '  #+END_QUERY',
    '#+BEGIN_QUERY',
    '{:title "No query"}',
    '#+END_QUERY',
    '#+BEGIN_QUERY',
    '{:query [:find ?b]}',
  }, graph.fences {
    '```md',
    '#+BEGIN_QUERY',
    '{:query [:find ?b :where [?b :block/marker "DOING"]]}',
    '#+END_QUERY',
    '```',
    '- #+BEGIN_QUERY',
    '  ; comment',
    '  {:title "Tasks"',
    '   :query [:find (pull ?b [*]) :in $ ?d ?s ?p :where [?b :block/marker "TODO"]]',
    '   :inputs [:+7d "ok" :current-page]}',
    '  #+END_QUERY',
    '#+BEGIN_QUERY',
    '{:title "No query"}',
    '#+END_QUERY',
    '#+BEGIN_QUERY',
    '{:query [:find ?b]}',
  })
  assert(#parsed_blocks == 3)
  assert(parsed_blocks[1].first_row == 6 and parsed_blocks[1].last_row == 11)
  assert(vim.deep_equal(parsed_blocks[1].inputs, { ':+7d', '"ok"', ':current-page' }))
  assert(parsed_blocks[2].error == 'Empty Logseq query')
  assert(parsed_blocks[3].error == 'Unclosed Logseq query block')

  local dashboard = write(root .. '/pages/Task___Dashboard.md', {
    '- #+BEGIN_QUERY',
    '  {:title "Tasks"',
    '   :query [:find (pull ?b [*]) :in $ ?d ?p :where [?b :block/marker "DOING"]]',
    '   :inputs [:+7d :current-page]}',
    '  #+END_QUERY',
  })
  local dash_buf = edit(dashboard)
  assert(rendered(dash_buf):find('Run query with <leader>go', 1, true))
  follow(3, ':find')
  assert(#requests == 16 and requests[16].method == 'logseq.App.getCurrentGraph')
  requests[16].reply { path = root }
  assert(#requests == 17 and requests[17].method == 'logseq.DB.datascriptQuery')
  assert(type(requests[17].args[2]) == 'number' and requests[17].args[3] == 'task/dashboard')
  requests[17].reply { { { content = 'Datalog task', page = { id = 42 } } } }
  assert(#requests == 18 and requests[18].method == 'logseq.DB.datascriptQuery')
  requests[18].reply { { 42, 'rock' } }
  assert(#requests == 19 and requests[19].method == 'logseq.App.getCurrentGraph')
  requests[19].reply { path = root }
  assert(rendered(dash_buf):find('Datalog task', 1, true))
  follow(5, 'END_QUERY')
  assert(#requests == 20 and requests[20].method == 'logseq.App.getCurrentGraph')
  requests[20].reply { path = root }
  assert(#selection.entries == 1 and selection.entries[1].path == rock)
end

local function run_discovery()
  -- End all attachments from the explicit-root setup before starting discovery.
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if graph.inside(root, api.nvim_buf_get_name(buf)) then api.nvim_buf_delete(buf, { force = true }) end
  end
  local first, second = root .. '/discovery-a', root .. '/discovery-b'
  local nested, broken = first .. '/nested', first .. '/broken'
  local note_lines = { '{{namespace Rock}}', '[[Rock]]', '{{query (todo NOW)}}' }
  for _, dir in ipairs { first, second, nested, broken } do
    write(dir .. '/.nvim-logseq-root', {})
  end
  local note_a = write(first .. '/journals/note.md', note_lines)
  local note_b = write(second .. '/journals/note.md', note_lines)
  local rock_a, rock_b = write(first .. '/pages/Rock.md'), write(second .. '/pages/Rock.md')
  write(first .. '/pages/Rock___Alpha.md')
  write(second .. '/pages/Rock___Beta.md')
  write(nested .. '/pages/Rock___Nested.md')
  local note_nested = write(nested .. '/journals/note.md', note_lines)
  local note_broken = write(broken .. '/journals/note.md', note_lines)
  local unmarked = write(root .. '/journals/unmarked.md', note_lines)
  local real = assert(vim.uv.fs_realpath(root))
  assert(graph.root(note_nested, nil, root) == real .. '/discovery-a/nested')
  assert(graph.root(note_nested, first, root) == real .. '/discovery-a', 'explicit root did not bypass nested marker')
  assert(not graph.root(note_nested, root .. '/missing', root), 'invalid override fell back to discovery')
  assert(not graph.root(note_broken, nil, root), 'broken marker fell back to an outer graph')
  assert(graph.root(unmarked, nil, root) == real, 'unmarked path did not use fallback')
  assert(not graph.root(unmarked), 'unmarked path resolved without a fallback')

  local requests, selection = {}, nil
  vim.ui.select = function(entries, _, accept) selection = { entries = entries, accept = accept } end
  logseq.setup {
    query_enabled = true,
    query_post = function(_, _, method, _, reply) requests[#requests + 1] = { method = method, reply = reply } end,
  }
  local invalid = edit(note_broken)
  assert(#extmarks(invalid, 'results') == 0 and vim.fn.exists ':LogseqRefresh' == 0)
  local inner = edit(note_nested)
  assert(rendered(inner):find('Nested', 1, true) and not rendered(inner):find('Alpha', 1, true))

  local a = edit(note_a)
  local win_a = api.nvim_get_current_win()
  vim.cmd.vsplit()
  local b = edit(note_b)
  local win_b = api.nvim_get_current_win()
  assert(rendered(a):find('Alpha', 1, true) and not rendered(a):find('Beta', 1, true))
  assert(rendered(b):find('Beta', 1, true) and not rendered(b):find('Alpha', 1, true))
  follow(2, 'Rock')
  assert(api.nvim_buf_get_name(0) == rock_b)
  edit(note_b)
  api.nvim_set_current_win(win_a)
  follow(2, 'Rock')
  assert(api.nvim_buf_get_name(0) == rock_a)
  edit(note_a)

  write(first .. '/pages/Rock___Fresh.md')
  write(second .. '/pages/Rock___NotRefreshed.md')
  vim.cmd.LogseqRefresh()
  assert(rendered(a):find('Fresh', 1, true) and not rendered(b):find('NotRefreshed', 1, true), 'refresh touched a different graph')

  follow(3, 'todo')
  requests[1].reply { path = second }
  assert(#requests == 1 and rendered(a):find('active Logseq graph', 1, true), 'query ran against another graph')
  follow(3, 'todo')
  requests[2].reply { path = first }
  assert(requests[3].method == 'logseq.DB.q')
  api.nvim_set_current_win(win_b)
  requests[3].reply { { content = 'First graph result', page = { name = 'rock' } } }
  requests[4].reply { path = first }
  assert(rendered(a):find('First graph result', 1, true) and not rendered(b):find('First graph result', 1, true))
  api.nvim_set_current_win(win_a)
  follow(3, 'todo')
  requests[5].reply { path = first }
  assert(selection.entries[1].path == rock_a, 'query result used a different graph index')

  follow(3, 'todo', true)
  vim.cmd.file { args = { second .. '/journals/moved.md' } }
  requests[6].reply { path = first }
  assert(#requests == 6 and api.nvim_get_current_buf() == a, 'old attachment sent a query after moving graphs')
  assert(rendered(a):find('Beta', 1, true) and rendered(a):find('Run query', 1, true), 'renamed buffer did not attach to the new graph')
end

local ok, err = xpcall(function()
  run()
  run_discovery()
end, debug.traceback)
vim.fn.delete(root, 'rf')
vim.fn.delete(root .. '-outside', 'rf')
if not ok then error(err) end
print 'Logseq tests passed: graph discovery and isolation, namespaces, links, outlines, and bounded query states'
