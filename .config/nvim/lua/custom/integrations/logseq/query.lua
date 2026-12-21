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

local function summarize(body, cap)
  if body == vim.NIL then body = {} end
  if type(body) ~= 'table' or not vim.islist(body) then return nil, 'Unexpected Logseq query results' end
  local rows = {}
  for i = 1, math.min(#body, cap) do
    local item = body[i]
    if type(item) ~= 'table' or vim.islist(item) then return nil, 'Unexpected Logseq query result item' end
    local page = type(item.page) == 'table' and item.page or item
    local name = page.originalName or page['original-name'] or page.name
    local text = item.content or name
    if type(text) ~= 'string' then text = '(result without display text)' end
    text = vim.trim(text:gsub('[%c]', ' '))
    if text == '' then text = '(empty block)' end
    if vim.fn.strchars(text) > 160 then text = vim.fn.strcharpart(text, 0, 160) .. '…' end
    rows[#rows + 1] = { label = text, page = type(name) == 'string' and name or nil }
  end
  return { rows = rows, remaining = math.max(0, #body - cap) }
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

function M.run(opts, dsl, callback, active)
  active = active or function() return true end
  local send, err, root = client(opts)
  if not send then return callback(nil, err) end
  check_graph(send, root, function(before_err)
    if not active() then return end
    if before_err then return callback(nil, before_err) end
    send('logseq.DB.q', { dsl }, function(body, query_err)
      if not active() then return end
      if query_err then return callback(nil, query_err) end
      local result, bad = summarize(body, opts.cap)
      if not result then return callback(nil, bad) end
      -- q has no graph argument; recheck before using the results, too.
      check_graph(send, root, function(after_err)
        if active() then callback(not after_err and result or nil, after_err) end
      end)
    end)
  end)
end

return M
