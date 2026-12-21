local graph = require 'custom.integrations.logseq.graph'
local M = {}

local function parse(lines)
  local ok, tree = pcall(function() return vim.treesitter.get_string_parser(table.concat(lines, '\n') .. '\n', 'markdown'):parse()[1] end)
  return ok and tree and tree:root() or nil
end

local function indent_bytes(line)
  local cols = 0
  for i = 1, #line do
    local char = line:sub(i, i)
    if char ~= ' ' and char ~= '\t' then return nil end
    -- CommonMark tabs advance to the next four-column stop, regardless of 'tabstop'.
    cols = cols + (char == '\t' and (4 - cols % 4) or 1)
    if cols == 4 then return i end
  end
end

local function walk(node, callback)
  if callback(node) == false then return end
  for child in node:iter_children() do
    if child:named() then walk(child, callback) end
  end
end

local function restore_outline(lines, first, last, result)
  local normalized, margins = {}, {}
  local siblings, evidence = 0, false
  for row = first, last do
    local line = lines[row]
    local margin = indent_bytes(line)
    if not margin and vim.trim(line) ~= '' then return end
    local stripped = line:sub((margin or 0) + 1)
    if stripped:match '^[-+*]%s+' then siblings = siblings + 1 end
    if stripped:match '^%s*[-+*]%s+[`~][`~][`~]' or (stripped:match '^%s*[-+*]%s+' and #graph.links(stripped) > 0) then evidence = true end
    normalized[#normalized + 1] = stripped
    margins[#margins + 1] = margin or 0
  end
  -- Avoid decorating real literal code just because a line begins with '-'.
  if siblings < 2 or not evidence then return end
  local root = parse(normalized)
  if not root or root:has_error() then return end
  local count = 0
  local markers, blocks, literal_code = {}, {}, {}
  walk(root, function(node)
    local kind = node:type()
    local row, col, end_row, end_col = node:range()
    if kind == 'indented_code_block' then
      for i = row + 1, end_row + (end_col > 0 and 1 or 0) do
        literal_code[i] = true
      end
      return false
    end
    if kind == 'list_item' then count = count + 1 end
    if kind:match '^list_marker_[%a_]+$' then
      local source = normalized[row + 1]
      local marker = source and source:match '^%s*()[-+*]%s'
      if marker and marker > col and marker <= end_col then markers[#markers + 1] = { row = first + row - 1, col = marker - 1 + margins[row + 1] } end
    elseif kind == 'fenced_code_block' then
      -- A node can also include continuation indentation on the next line.
      -- Use the actual delimiters to mark just the fenced region.
      local delimiters = {}
      for child in node:iter_children() do
        if child:type() == 'fenced_code_block_delimiter' then delimiters[#delimiters + 1] = child:start() end
      end
      if #delimiters == 2 then blocks[#blocks + 1] = { first = first + delimiters[1] - 1, last = first + delimiters[2] - 1 } end
      return false
    end
  end)
  if count < 2 then return end
  vim.list_extend(result.bullets, markers)
  vim.list_extend(result.blocks, blocks)
  local literal = graph.fences(normalized)
  for i, line in ipairs(normalized) do
    if not literal[i] and not literal_code[i] then
      for _, link in ipairs(graph.links(line)) do
        result.links[#result.links + 1] = { row = first + i - 2, first = link.first - 1 + margins[i], last = link.last + margins[i] }
      end
    end
  end
end

function M.scan(lines)
  local result = { bullets = {}, blocks = {}, links = {} }
  local root = parse(lines)
  if not root then return result, false end
  walk(root, function(node)
    if node:type() == 'indented_code_block' then
      local parent = node:parent()
      if parent and (parent:type() == 'section' or parent:type() == 'document') then
        local first, _, last, col = node:range()
        restore_outline(lines, first + 1, last + (col > 0 and 1 or 0), result)
      end
      return false
    end
  end)
  return result, true
end

function M.render(buf, ns, lines)
  local result, parsed = M.scan(lines)
  for _, bullet in ipairs(result.bullets) do
    vim.api.nvim_buf_set_extmark(buf, ns, bullet.row, bullet.col, {
      virt_text = { { '•', 'LogseqOutlineBullet' } },
      virt_text_pos = 'overlay',
      virt_text_hide = true,
      priority = 120,
    })
  end
  for _, block in ipairs(result.blocks) do
    for row = block.first, block.last do
      vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { line_hl_group = 'LogseqOutlineCode', priority = 110 })
    end
  end
  for _, link in ipairs(result.links) do
    vim.api.nvim_buf_set_extmark(buf, ns, link.row, link.first, {
      end_col = link.last,
      hl_group = 'Underlined',
      priority = 120,
    })
  end
  return parsed
end

return M
