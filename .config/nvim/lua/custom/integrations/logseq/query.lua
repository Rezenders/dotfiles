local M = {}

local function quoted(value) return '"' .. value:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end

-- Logseq 0.10.15 HTTP API. Feed the token and the query to curl via stdin,
-- not its command line. Ignore ~/.curlrc and proxy variables for this endpoint.
local function post(port, token, method, args, callback)
  local payload = vim.json.encode { method = method, args = args }
  local input = table.concat({
    'header = ' .. quoted 'Content-Type: application/json',
    'header = ' .. quoted('Authorization: Bearer ' .. token),
    'data-binary = ' .. quoted(payload),
  }, '\n') .. '\n'
  local ok = pcall(
    vim.system,
    {
      'curl',
      '--disable',
      '--silent',
      '--fail',
      '--noproxy',
      '*',
      '--proto',
      '=http',
      '--max-time',
      '1.5',
      '--max-filesize',
      '262144',
      '--config',
      '-',
      ('http://127.0.0.1:%d/api'):format(port),
    },
    { stdin = input, text = true, timeout = 2000, env = { LOGSEQ_API_TOKEN = '' } },
    vim.schedule_wrap(function(result)
      if result.code ~= 0 then
        local errors = {
          [7] = 'Logseq HTTP API is unavailable',
          [22] = 'Logseq API rejected the request (check the token and API server)',
          [28] = 'Logseq API timed out',
          [63] = 'Logseq API response was too large',
          [124] = 'Logseq API timed out',
        }
        callback(nil, errors[result.code] or 'Logseq API request failed')
        return
      end
      local decoded, body = pcall(vim.json.decode, result.stdout or '')
      if not decoded or (type(body) == 'table' and body.error ~= nil) then
        callback(nil, 'Logseq returned an invalid or failed API response')
        return
      end
      callback(body)
    end)
  )
  if not ok then callback(nil, 'Unable to start curl for the Logseq API') end
end

local function canonical_dir(path)
  if type(path) ~= 'string' or not vim.startswith(path, '/') or path:find '%z' then return end
  local real = vim.uv.fs_realpath(path)
  if real and (vim.uv.fs_stat(real) or {}).type == 'directory' then return real end
end

local function date_offset(unit, delta)
  local now = os.date '*t'
  local target = { year = now.year, month = now.month, day = now.day, hour = 0, min = 0, sec = 0 }
  if unit == 'd' then
    target.day = target.day + delta
  elseif unit == 'w' then
    target.day = target.day + delta * 7
  elseif unit == 'm' then
    target.month = target.month + delta
  elseif unit == 'y' then
    target.year = target.year + delta
  end
  local ts = os.time(target)
  local d = os.date('*t', ts)
  return d.year * 10000 + d.month * 100 + d.day, ts * 1000
end

local function resolve_input(raw, page_name)
  if raw == ':today' then return (date_offset('d', 0)) end
  if raw == ':yesterday' then return (date_offset('d', -1)) end
  if raw == ':tomorrow' then return (date_offset('d', 1)) end
  if raw == ':today-ms' then return select(2, date_offset('d', 0)) end
  if raw == ':yesterday-ms' then return select(2, date_offset('d', -1)) end
  if raw == ':tomorrow-ms' then return select(2, date_offset('d', 1)) end
  local is_ms = vim.endswith(raw, '-ms')
  local base = is_ms and raw:sub(1, -4) or raw
  local sign, num, unit = base:match '^:([+-])(%d+)([dwmy])$'
  if sign then
    local delta = tonumber(num) * (sign == '-' and -1 or 1)
    local ymd, epoch_ms = date_offset(unit, delta)
    return is_ms and epoch_ms or ymd
  end
  if raw == ':current-page' or raw == ':query-page' then
    if not page_name or page_name == '' then return nil, 'Current page name is unavailable for ' .. raw end
    return vim.fn.tolower(page_name)
  end
  if raw == 'true' then return true end
  if raw == 'false' then return false end
  if raw:match '^%-?%d+$' or raw:match '^%-?%d+%.%d+$' then return tonumber(raw) end
  if raw:sub(1, 1) == '"' and raw:sub(-1) == '"' and #raw >= 2 then
    return (raw:sub(2, -2):gsub('\\(.)', function(c)
      if c == 'n' then return '\n' end
      if c == 't' then return '\t' end
      return c
    end))
  end
  return nil, 'Unsupported Logseq query input: ' .. raw
end

local function resolve_inputs(inputs, page_name)
  local resolved = {}
  for _, raw in ipairs(inputs or {}) do
    local val, err = resolve_input(raw, page_name)
    if err then return nil, err end
    resolved[#resolved + 1] = val
  end
  return resolved
end

local function unwrap_item(item)
  if type(item) ~= 'table' then return nil end
  if vim.islist(item) then
    for _, elem in ipairs(item) do
      if type(elem) == 'table' and not vim.islist(elem) and (elem.content ~= nil or elem.originalName or elem['original-name'] or elem.name) then
        return elem
      end
    end
    return type(item[1]) == 'table' and not vim.islist(item[1]) and item[1] or nil
  end
  if item.content == nil and type(item.block) == 'table' and not vim.islist(item.block) then
    return item.block
  end
  return item
end

local function summarize(body, cap)
  if body == vim.NIL then body = {} end
  if type(body) ~= 'table' or not vim.islist(body) then return nil, 'Unexpected Logseq query results' end
  local rows, page_ids, seen_ids = {}, {}, {}
  for i = 1, math.min(#body, cap) do
    local entry = unwrap_item(body[i])
    if not entry then return nil, 'Unexpected Logseq query result item' end
    local page = type(entry.page) == 'table' and entry.page or entry
    local name = page.originalName or page['original-name'] or page.name
    local page_id = type(name) ~= 'string' and type(page.id) == 'number' and page.id or nil
    if page_id and not seen_ids[page_id] then
      seen_ids[page_id] = true
      page_ids[#page_ids + 1] = page_id
    end
    local text = entry.content or name
    if type(text) ~= 'string' then text = '(result without display text)' end
    text = vim.trim(text:gsub('[%c]', ' '))
    if text == '' then text = '(empty block)' end
    if vim.fn.strchars(text) > 160 then text = vim.fn.strcharpart(text, 0, 160) .. '…' end
    rows[#rows + 1] = { label = text, page = type(name) == 'string' and name or nil, page_id = page_id }
  end
  return { rows = rows, remaining = math.max(0, #body - cap), page_ids = page_ids }
end

local function client(opts)
  if not opts.enabled then return nil, 'Logseq queries are disabled' end
  local token = vim.env.LOGSEQ_API_TOKEN
  if not token or token == '' or token:find '[%c]' then return nil, 'Set LOGSEQ_API_TOKEN to enable Logseq queries' end
  if not opts.post and vim.fn.executable 'curl' ~= 1 then return nil, 'curl is required for Logseq queries' end
  local root = canonical_dir(opts.root)
  if not root then return nil, 'Logseq graph directory is unavailable' end
  local post_request = opts.post or post
  return function(method, args, callback) post_request(opts.port, token, method, args, callback) end, nil, root
end

local function check_graph(send, root, callback)
  send('logseq.App.getCurrentGraph', {}, function(body, err)
    if err then return callback(err) end
    local reported = type(body) == 'table' and canonical_dir(body.path)
    if reported ~= root then return callback 'The active Logseq graph does not match this buffer' end
    callback()
  end)
end

function M.check_graph(opts, callback)
  local send, err, root = client(opts)
  if not send then return callback(err) end
  check_graph(send, root, callback)
end

local function resolve_page_names(send, result, callback)
  local ids = result.page_ids
  result.page_ids = nil
  if not ids or #ids == 0 then return callback() end
  send('logseq.DB.datascriptQuery', { '[:find ?id ?name :in $ [?id ...] :where [?id :block/name ?name]]', ids }, function(body)
    if type(body) == 'table' and vim.islist(body) then
      local by_id = {}
      for _, pair in ipairs(body) do
        if type(pair) == 'table' and type(pair[1]) == 'number' and type(pair[2]) == 'string' then by_id[pair[1]] = pair[2] end
      end
      for _, row in ipairs(result.rows) do
        if not row.page and row.page_id then row.page = by_id[row.page_id] end
        row.page_id = nil
      end
    end
    callback()
  end)
end

function M.run(opts, spec, callback, active)
  active = active or function() return true end
  local send, err, root = client(opts)
  if not send then return callback(nil, err) end
  local method, args = 'logseq.DB.q', { spec }
  if type(spec) == 'table' and spec.query_type == 'datalog' then
    local inputs, input_err = resolve_inputs(spec.inputs, spec.page_name)
    if not inputs then return callback(nil, input_err) end
    method = 'logseq.DB.datascriptQuery'
    args = { spec.datalog }
    for _, val in ipairs(inputs) do
      args[#args + 1] = val
    end
  end
  check_graph(send, root, function(before_err)
    if not active() then return end
    if before_err then return callback(nil, before_err) end
    send(method, args, function(body, query_err)
      if not active() then return end
      if query_err then return callback(nil, query_err) end
      local result, bad = summarize(body, opts.cap)
      if not result then return callback(nil, bad) end
      resolve_page_names(send, result, function()
        if not active() then return end
        -- Query endpoints have no graph argument; recheck before using the results, too.
        check_graph(send, root, function(after_err)
          if active() then callback(not after_err and result or nil, after_err) end
        end)
      end)
    end)
  end)
end

return M
