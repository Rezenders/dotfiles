local graph = require 'custom.integrations.logseq.graph'
local outline = require 'custom.integrations.logseq.outline'
local query = require 'custom.integrations.logseq.query'
local api = vim.api
local M = {}

local follow_key = '<leader>go'
local external = { pdf = true, svg = true, png = true, jpg = true, jpeg = true, gif = true, webp = true, mp4 = true, mp3 = true, zip = true }

local function notify(message) vim.notify(message, vim.log.levels.WARN, { title = 'Logseq' }) end

local function display(text) return (text:gsub('[%c]', ' ')) end

local function open_path(path, note)
  local stat = vim.uv.fs_stat(path)
  if not stat or (stat.type ~= 'file' and stat.type ~= 'directory') then return notify('File not found: ' .. display(path)) end
  local ext = (path:match '%.([%w]+)$' or ''):lower()
  if note or (stat.type == 'file' and not external[ext] and vim.filetype.match { filename = path }) then
    local ok, err = pcall(vim.cmd.edit, { args = { path }, magic = { file = false, bar = false } })
    if not ok then notify(tostring(err)) end
  else
    local _, err = vim.ui.open(path)
    if err then notify(err) end
  end
end

function M.setup(config)
  config = config or {}
  local root_override = config.root ~= nil and vim.fs.normalize(config.root) or nil
  local fallback = vim.fs.normalize '~/git/mynotes'
  local port = config.query_port or 12315
  assert(type(port) == 'number' and port >= 1 and port <= 65535 and port == math.floor(port), 'Invalid Logseq API port')
  local display_limit = config.display_limit or 12
  local query_opts = {
    enabled = config.query_enabled == true,
    port = port,
    cap = config.query_result_cap or 30,
    post = config.query_post, -- Test seam; real requests use the bounded local transport.
  }
  local ns_results = api.nvim_create_namespace 'custom.logseq.results'
  local ns_outline = api.nvim_create_namespace 'custom.logseq.outline'
  local states, graphs = {}, {}
  local group = api.nvim_create_augroup('custom.logseq', { clear = true })

  local function highlights()
    api.nvim_set_hl(0, 'LogseqTreePage', { default = true, link = 'Underlined' })
    api.nvim_set_hl(0, 'LogseqTreeHint', { default = true, link = 'Comment' })
    api.nvim_set_hl(0, 'LogseqOutlineBullet', { default = true, link = 'Special' })
    api.nvim_set_hl(0, 'LogseqOutlineCode', { default = true, link = 'RenderMarkdownCode' })
  end
  highlights()
  api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })

  local function live(buf, state)
    return states[buf] == state and api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'markdown' and api.nvim_buf_get_name(buf) == state.path
  end

  local function snapshot(buf, state)
    local tick = api.nvim_buf_get_changedtick(buf)
    if tick ~= state.tick then
      state.tick = tick
      state.lines = api.nvim_buf_get_lines(buf, 0, -1, false)
      state.fences = graph.fences(state.lines)
      state.macros = {}
      state.query_blocks = graph.query_blocks(state.lines, state.fences)
      local current_queries = {}
      for row, line in ipairs(state.lines) do
        local macro = not state.fences[row] and graph.macro(line)
        if macro then
          state.macros[row] = macro
          if macro.kind == 'query' and not macro.error then current_queries[macro.value] = true end
        end
      end
      for _, block in ipairs(state.query_blocks) do
        state.macros[block.render_row] = block
        if not block.error then current_queries[block.value] = true end
      end
      for value in pairs(state.queries) do
        if not current_queries[value] then state.queries[value] = nil end
      end
    end
  end

  local function render(buf, state)
    if not live(buf, state) then return end
    snapshot(buf, state)
    api.nvim_buf_clear_namespace(buf, ns_results, 0, -1)
    if state.drawn_tick ~= state.tick then
      api.nvim_buf_clear_namespace(buf, ns_outline, 0, -1)
      local rendered_outline = not state.enabled or outline.render(buf, ns_outline, state.lines)
      if rendered_outline then state.drawn_tick = state.tick end
    end
    if not state.enabled then return end
    -- Reuse a lookup in this graph's index when a buffer repeats a macro.
    local workspace = state.workspace
    local trees = {}
    for row, macro in pairs(state.macros) do
      local output, message = {}, macro.error
      local indent = vim.fn.strdisplaywidth(state.lines[macro.first_row or row]:match '^%s*' or '') + 2
      local prefix = string.rep(' ', math.min(32, indent))
      local function add(label, hl) output[#output + 1] = { { prefix .. display(label), hl or 'LogseqTreeHint' } } end
      if not message and macro.kind == 'namespace' then
        local tree = trees[macro.value] or graph.namespace(workspace.index, macro.value)
        trees[macro.value] = tree
        if not tree then
          message = workspace.index_error or 'Logseq pages directory is unavailable'
        elseif #tree.rows == 0 then
          message = 'No pages in namespace: ' .. macro.value
        else
          local limit = math.min(#tree.rows, display_limit)
          for i = 1, limit do
            local item = tree.rows[i]
            add(item.branch .. item.label, item.path and 'LogseqTreePage' or 'LogseqTreeHint')
          end
          if #tree.rows > limit then message = ('… %d more (use <leader>go)'):format(#tree.rows - limit) end
        end
      elseif not message then
        local entry = state.queries[macro.value]
        if not workspace.query_opts.enabled then
          message = 'Query disabled (set LOGSEQ_QUERY=1)'
        elseif not entry then
          message = 'Run query with <leader>go'
        elseif entry.message then
          message = entry.message
        elseif entry.result then
          local rows = entry.result.rows
          local limit = math.min(#rows, display_limit)
          for i = 1, limit do
            local item = rows[i]
            add('· ' .. item.label, item.page and 'LogseqTreePage' or 'LogseqTreeHint')
          end
          local remaining = #rows - limit + entry.result.remaining
          if remaining > 0 then message = ('… %d more results'):format(remaining) end
          if #rows == 0 then message = 'No query results' end
        end
      end
      if message then add(message) end
      if #output > 0 then api.nvim_buf_set_extmark(buf, ns_results, row - 1, 0, { virt_lines = output, undo_restore = false }) end
    end
  end

  local function refresh_index(workspace)
    workspace.index, workspace.index_error = graph.scan(workspace.root)
    for buf, state in pairs(states) do
      if state.workspace == workspace and live(buf, state) and vim.fn.bufwinid(buf) ~= -1 then render(buf, state) end
    end
  end

  local function schedule_index(workspace)
    if workspace.refresh_pending then return end
    workspace.refresh_pending = true
    vim.defer_fn(function()
      workspace.refresh_pending = false
      for buf, state in pairs(states) do
        if state.workspace == workspace and live(buf, state) then return refresh_index(workspace) end
      end
    end, 180)
  end

  local function select_page(buf, state, entries, prompt, validate_query)
    if #entries == 0 then return notify 'No page files to open' end
    local win = api.nvim_get_current_win()
    local function active() return live(buf, state) and api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf end
    vim.ui.select(entries, {
      prompt = prompt,
      kind = validate_query and 'logseq_query' or nil,
      format_item = function(item) return display(item.label or item.name) end,
    }, function(item)
      if not item or not active() then return end
      if validate_query then
        validate_query(function()
          if active() then open_path(item.path, true) end
        end)
      else
        open_path(item.path, true)
      end
    end)
  end

  local function select_query(buf, state, value, entry)
    local win = api.nvim_get_current_win()
    local function active()
      if not live(buf, state) then return false end
      snapshot(buf, state)
      return state.queries[value] == entry
    end
    local function validate(next_step)
      if not active() then return end
      query.check_graph(state.workspace.query_opts, function(err)
        if not active() then return end
        if err then
          state.queries[value] = { message = err }
          render(buf, state)
          return notify(err)
        end
        next_step()
      end)
    end
    validate(function()
      if api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf then
        select_page(buf, state, entry.choices, 'Logseq query targets:', validate)
      end
    end)
  end

  local function page_name_for(state)
    local stem = vim.fn.fnamemodify(state.path, ':t:r')
    return (stem:gsub('___', '/'))
  end

  local function run_query(buf, state, macro)
    local value = macro.value
    if state.queries[value] and state.queries[value].running then return end
    local pending = { running = true, message = 'Running Logseq query…' }
    state.queries[value] = pending
    render(buf, state)
    local function active()
      if not live(buf, state) then return false end
      snapshot(buf, state)
      return state.queries[value] == pending
    end
    local spec = value
    if macro.query_type == 'datalog' then
      spec = {
        query_type = 'datalog',
        datalog = macro.datalog,
        inputs = macro.inputs,
        page_name = page_name_for(state),
      }
    end
    query.run(state.workspace.query_opts, spec, function(result, err)
      if not active() then return end
      state.queries[value] = { result = result, message = err }
      render(buf, state)
      if err then return notify(err) end
      local choices = {}
      for _, item in ipairs(result.rows) do
        local path = item.page and graph.page(state.workspace.index, item.page)
        if path then table.insert(choices, { path = path, label = item.label }) end
      end
      -- Don't interrupt editing with a picker when an async result arrives.
      -- Repeat the follow action on a completed query to choose a cached item.
      state.queries[value].choices = choices
    end, active)
  end

  local function macro_at(state, row, col)
    local macro = state.macros[row]
    if macro and macro.first and col >= macro.first and col <= macro.last then return macro end
    for _, block in ipairs(state.query_blocks or {}) do
      if row >= block.first_row and row <= block.last_row then return block end
    end
  end

  local function follow(buf, state, force_query)
    if not live(buf, state) then return end
    snapshot(buf, state)
    local cursor = api.nvim_win_get_cursor(0)
    local row, col = cursor[1], cursor[2] + 1
    local macro = macro_at(state, row, col)
    if macro then
      if macro.error then return notify(macro.error) end
      if macro.kind == 'query' then
        local entry = state.queries[macro.value]
        if not force_query and entry and entry.choices and #entry.choices > 0 then return select_query(buf, state, macro.value, entry) end
        return run_query(buf, state, macro)
      end
      refresh_index(state.workspace)
      local tree, err = graph.namespace(state.workspace.index, macro.value)
      if not tree then return notify(err) end
      return select_page(buf, state, tree.choices, 'Logseq namespace: ' .. macro.value)
    end
    if force_query then return notify 'Place the cursor on a Logseq query first' end
    if not state.fences[row] then
      for _, link in ipairs(graph.links(state.lines[row])) do
        if col >= link.first and col <= link.last then
          if link.error then return notify(link.error) end
          if link.kind == 'file' then return open_path(link.value, false) end
          refresh_index(state.workspace)
          local path, err = graph.page(state.workspace.index, link.value)
          if path then return open_path(path, true) end
          return notify(err)
        end
      end
    end
    notify 'No Logseq link, namespace, or query under the cursor'
  end

  local function detach(buf)
    if not states[buf] then return end
    states[buf] = nil
    if not api.nvim_buf_is_valid(buf) then return end
    api.nvim_buf_clear_namespace(buf, ns_results, 0, -1)
    api.nvim_buf_clear_namespace(buf, ns_outline, 0, -1)
    pcall(vim.keymap.del, 'n', follow_key, { buffer = buf })
    for _, name in ipairs { 'LogseqRefresh', 'LogseqRenderToggle', 'LogseqQueryRefresh' } do
      pcall(api.nvim_buf_del_user_command, buf, name)
    end
  end

  local function attach(buf)
    if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= 'markdown' then return detach(buf) end
    local path = api.nvim_buf_get_name(buf)
    local root = graph.root(path, root_override, fallback)
    if not root then return detach(buf) end
    local workspace = graphs[root]
    if not workspace then
      workspace = { root = root, query_opts = vim.tbl_extend('force', query_opts, { root = root }) }
      graphs[root] = workspace
    end
    local state = states[buf]
    if state and state.workspace ~= workspace then
      detach(buf)
      state = nil
    end
    if not state then
      state = { path = path, workspace = workspace, enabled = true, queries = {} }
      states[buf] = state
      vim.keymap.set('n', follow_key, function() follow(buf, state) end, { buffer = buf, desc = 'Go to Logseq target' })
      api.nvim_buf_create_user_command(buf, 'LogseqRefresh', function() refresh_index(workspace) end, { desc = 'Refresh Logseq page index and decorations' })
      api.nvim_buf_create_user_command(buf, 'LogseqRenderToggle', function()
        state.enabled = not state.enabled
        state.drawn_tick = nil
        render(buf, state)
      end, { desc = 'Toggle in-buffer Logseq decorations' })
      api.nvim_buf_create_user_command(buf, 'LogseqQueryRefresh', function() follow(buf, state, true) end, { desc = 'Run the Logseq query again' })
    end
    state.path = path
    if not workspace.index and not workspace.index_error then
      workspace.index, workspace.index_error = graph.scan(root)
    end
    render(buf, state)
    schedule_index(workspace)
  end

  api.nvim_create_autocmd({ 'FileType', 'BufEnter', 'BufFilePost' }, { group = group, callback = function(args) attach(args.buf) end })
  api.nvim_create_autocmd({ 'FocusGained', 'BufWritePost' }, {
    group = group,
    callback = function(args)
      local state = states[args.buf]
      if state then schedule_index(state.workspace) end
    end,
  })
  api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI', 'TextChangedP' }, {
    group = group,
    callback = function(args)
      local buf = args.buf
      local state = states[buf]
      if not state then return end
      state.pending = (state.pending or 0) + 1
      local generation = state.pending
      vim.defer_fn(function()
        if live(buf, state) and state.pending == generation then render(buf, state) end
      end, 100)
    end,
  })
  api.nvim_create_autocmd({ 'BufUnload', 'BufWipeout' }, { group = group, callback = function(args) detach(args.buf) end })
  for _, buf in ipairs(api.nvim_list_bufs()) do
    attach(buf)
  end
end

return M
