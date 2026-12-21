local M = {}
local uv = vim.uv

function M.inside(root, path)
  if not vim.startswith(path, '/') then return false end
  local prefix = root == '/' and '/' or root .. '/'
  local normalized = vim.fs.normalize(path, { plain = true })
  return #normalized > #prefix and vim.startswith(normalized, prefix)
end

local function canonical_dir(path)
  local real = uv.fs_realpath(path)
  if real and (uv.fs_stat(real) or {}).type == 'directory' then return real end
end

local function configured_root(path, root)
  if not vim.startswith(root, '/') then return end
  local real = canonical_dir(root)
  if real and (M.inside(root, path) or (real ~= root and M.inside(real, path))) then return real end
end

function M.root(path, override, fallback)
  if not vim.startswith(path, '/') then return end
  if override ~= nil then return configured_root(path, override) end

  local dir = vim.fs.dirname(vim.fs.normalize(path, { plain = true }))
  while dir do
    local marker = uv.fs_lstat(vim.fs.joinpath(dir, '.nvim-logseq-root'))
    if marker then
      -- A broken inner marker must not silently select an outer graph.
      if marker.type ~= 'file' or (uv.fs_stat(vim.fs.joinpath(dir, 'pages')) or {}).type ~= 'directory' then return end
      return canonical_dir(dir)
    end
    local parent = vim.fs.dirname(dir)
    if parent == dir then break end
    dir = parent
  end
  if fallback then return configured_root(path, fallback) end
end

local function components(name) return vim.split(name, '/', { plain = true }) end

function M.scan(root)
  local dir = vim.fs.joinpath(root, 'pages')
  local req = uv.fs_scandir(dir)
  if not req then return nil, 'Logseq pages directory is unavailable' end
  local index = { entries = {}, lookup = {} }
  while true do
    local file, kind = uv.fs_scandir_next(req)
    if not file then break end
    local name = file:match '^(.+)%.md$'
    local path = vim.fs.joinpath(dir, file)
    if name and (kind == 'file' or (not kind and (uv.fs_lstat(path) or {}).type == 'file')) then
      name = name:gsub('___', '/')
      local entry = { name = name, path = path }
      local key = vim.fn.tolower(name)
      index.lookup[key] = index.lookup[key] or {}
      table.insert(index.lookup[key], entry)
      table.insert(index.entries, entry)
    end
  end
  table.sort(index.entries, function(a, b) return a.name < b.name end)
  return index
end

function M.page(index, name)
  if not index then return nil, 'Logseq pages directory is unavailable' end
  local matches = index.lookup[vim.fn.tolower(name)] or {}
  for _, entry in ipairs(matches) do
    if entry.name == name then return entry.path end
  end
  if #matches == 1 then return matches[1].path end
  return nil, (#matches > 1 and 'Ambiguous Logseq page: ' or 'No Logseq page file for: ') .. name
end

function M.namespace(index, name)
  if not index then return nil, 'Logseq pages directory is unavailable' end
  local prefix = vim.fn.tolower(name) .. '/'
  local levels = #components(name)
  local tree = { children = {}, by_label = {} }
  for _, entry in ipairs(index.entries) do
    if vim.startswith(vim.fn.tolower(entry.name), prefix) then
      local segments = components(entry.name)
      local parent = tree
      for i = levels + 1, #segments do
        local label = segments[i]
        local key = vim.fn.tolower(label)
        local child = parent.by_label[key]
        if not child then
          child = { label = label, children = {}, by_label = {}, depth = i - levels }
          parent.by_label[key] = child
          table.insert(parent.children, child)
        end
        if i == #segments then
          child.path = child.path or entry.path
          -- Distinct files can have the same case-insensitive logical name.
          -- They remain separately selectable, without fictional parent pages.
          child.pages = child.pages or {}
          table.insert(child.pages, entry)
        end
        parent = child
      end
    end
  end
  local rows, choices = {}, {}
  local function flatten(parent, guide)
    table.sort(parent.children, function(a, b) return a.label < b.label end)
    for i, child in ipairs(parent.children) do
      local last = i == #parent.children
      child.branch = guide .. (last and '└─ ' or '├─ ')
      table.insert(rows, child)
      for _, entry in ipairs(child.pages or {}) do
        table.insert(choices, entry)
      end
      flatten(child, child.depth < 12 and guide .. (last and '   ' or '│  ') or guide)
    end
  end
  flatten(tree, '')
  return { rows = rows, choices = choices }
end

local function strip_marker(text)
  local rest, count = text:gsub('^[-*+]%s+', '', 1)
  if count == 0 then rest = rest:gsub('^%d+[.)]%s+', '', 1) end
  return rest
end

-- Shared by the macro scan, link following, and the outline display. Treat
-- fenced snippets as literal even when a generic Markdown parser misses them.
function M.fences(lines)
  local rows, open = {}, nil
  for i, line in ipairs(lines) do
    local rest = line:gsub('^%s*', '')
    if open then
      rows[i] = 'body'
      local closing = rest:match('^(' .. open.char .. '+)%s*$')
      if closing and #closing >= open.width then
        rows[i] = 'close'
        open = nil
      end
    else
      rest = strip_marker(rest)
      local run = rest:match '^(`+)' or rest:match '^(~+)'
      if run and #run >= 3 and (run:sub(1, 1) ~= '`' or not rest:sub(#run + 1):find('`', 1, true)) then
        open = { char = run:sub(1, 1), width = #run }
        rows[i] = 'open'
      end
    end
  end
  return rows
end

function M.macro(line)
  local text = strip_marker((line:gsub('^%s*', '')))
  local kind, arg = text:match '^{{([%w_-]+)%s*(.-)}}%s*$'
  if kind ~= 'namespace' and kind ~= 'query' then return end
  local first = assert(line:find('{{', 1, true))
  local last = #line:gsub('%s+$', '')
  arg = vim.trim(arg)
  local err
  if kind == 'namespace' then
    if vim.startswith(arg, '[[') and vim.endswith(arg, ']]') then arg = vim.trim(arg:sub(3, -3)) end
    if arg == '' or arg:find '[%[%]{}]' or arg:find('//', 1, true) or arg:match '^/' or arg:match '/$' then err = 'Malformed Logseq namespace' end
  elseif arg == '' then
    err = 'Empty Logseq query'
  end
  return { kind = kind, value = arg, first = first, last = last, error = err }
end

function M.local_path(value)
  if value:sub(1, 1) == '<' and value:sub(-1) == '>' then value = value:sub(2, -2) end
  if vim.startswith(value, 'file://') then
    local rest = value:sub(8)
    if vim.startswith(rest, 'localhost/') then rest = rest:sub(10) end
    if not vim.startswith(rest, '/') then return nil, 'Only local file URLs are supported' end
    value = vim.uri_decode(rest)
  elseif not vim.startswith(value, '/') then
    return nil
  end
  if value:find '%z' then return nil, 'Invalid local path' end
  return value
end

function M.links(line)
  local found, from = {}, 1
  while true do
    local a, b, target = line:find('%[%[([^%[%]]+)%]%]', from)
    if not a then break end
    table.insert(found, { kind = 'page', value = vim.trim(target), first = a, last = b })
    from = b + 1
  end
  from = 1
  while true do
    local a, b, target = line:find('%b[](%b())', from)
    if not a then break end
    target = vim.trim(target:sub(2, -2))
    -- Markdown allows a title after the destination. A raw local path can
    -- still contain spaces; only strip a recognized title delimiter.
    target = target:match '^(<[^>]+>)%s+%b()%s*$' or target:match '^(.-)%s+"[^"]*"$' or target:match "^(.-)%s+'[^']*'$" or target
    local path, err = M.local_path(target)
    if path or err then
      if line:sub(a - 1, a - 1) == '!' then a = a - 1 end
      table.insert(found, { kind = 'file', value = path, error = err, first = a, last = b })
    end
    from = b + 1
  end
  from = 1
  while true do
    local a, b, target = line:find('<(file://[^<>]+)>', from)
    if not a then break end
    local path, err = M.local_path(target)
    table.insert(found, { kind = 'file', value = path, error = err, first = a, last = b })
    from = b + 1
  end
  -- A bare URL occupying the whole Logseq block has an unambiguous end,
  -- so this also supports unescaped spaces without consuming prose.
  local payload = strip_marker((line:gsub('^%s*', '')))
  if #found == 0 and vim.startswith(payload, 'file://') then
    local value = vim.trim(payload)
    local start = assert(line:find('file://', 1, true))
    local path, err = M.local_path(value)
    return { { kind = 'file', value = path, error = err, first = start, last = start + #value - 1 } }
  end
  from = 1
  while true do
    local a, b, target = line:find('(file://[^%s<>%)%]]+)', from)
    if not a then break end
    if not vim.iter(found):any(function(link) return a >= link.first and b <= link.last end) then
      local path, err = M.local_path(target)
      table.insert(found, { kind = 'file', value = path, error = err, first = a, last = b })
    end
    from = b + 1
  end
  return found
end

return M
