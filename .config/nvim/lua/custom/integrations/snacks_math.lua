-- Local placement overrides for Markdown math.
local M = {}
local installed = false

local function math_kind(p)
  local opts = p.opts
  local range = opts.range
  if not (opts.inline and opts.type == 'math' and range and range[1] == range[3]) then return false end
  if not vim.api.nvim_buf_is_valid(p.buf) or vim.bo[p.buf].filetype ~= 'markdown' then return false end

  local line = vim.api.nvim_buf_get_lines(p.buf, range[1] - 1, range[1], false)[1] or ''
  local text = line:sub(range[2] + 1, range[4])
  if #text > 4 and text:sub(1, 2) == '$$' and text:sub(-2) == '$$' then
    local prefix = line:sub(1, range[2])
    if prefix:match '^%s*%-%s+$' and line:sub(range[4] + 1):match '^%s*$' then
      return 'bullet', vim.api.nvim_buf_call(p.buf, function() return vim.fn.strdisplaywidth(prefix) end)
    end
  elseif #text > 2 and text:sub(1, 1) == '$' and text:sub(-1) == '$' and text:sub(1, 2) ~= '$$' and text:sub(-2) ~= '$$' then
    return 'inline', 0
  end
end

local function positive(value) return type(value) == 'number' and value > 0 and value < math.huge end

local function dimensions(p, wins, cell, kind, indent)
  local info = p.img.info
  if
    not (
      info
      and info.size
      and info.dpi
      and positive(info.size.width)
      and positive(info.size.height)
      and positive(info.dpi.width)
      and positive(info.dpi.height)
      and positive(cell.scale)
      and positive(cell.cell_width)
      and positive(cell.cell_height)
    )
  then
    return
  end

  local limit = math.min(p.opts.width or vim.o.columns, p.opts.max_width or vim.o.columns)
  for _, win in ipairs(wins) do
    local view = vim.fn.getwininfo(win)[1]
    if view then limit = math.min(limit, view.width - view.textoff - indent) end
  end
  limit = math.max(1, limit)

  -- Match Snacks' DPI conversion, but scale before rounding to whole cells.
  local width = info.size.width / info.dpi.width * 96 * cell.scale / cell.cell_width
  local height = info.size.height / info.dpi.height * 96 * cell.scale / cell.cell_height
  local scale = math.min(1, limit / width)
  if kind == 'inline' then scale = math.min(scale, 1 / height) end
  local cols = math.max(1, math.min(limit, math.floor(width * scale + 0.5)))
  local rows = kind == 'inline' and 1 or math.max(1, math.floor(height * scale + 0.5))
  return cols, rows
end

-- Reuse Snacks' Kitty placeholder encoding, but put the entire grid below the
-- bullet as virtual lines. The proxy captures marks without changing the placement.
local function render_bullet(p, loc, render_grid)
  local lines = {}
  local padding = { string.rep(' ', loc.math_bullet_indent) }
  local proxy = setmetatable({
    is_concealed = function() return false end,
    _render = function(_, marks)
      for _, mark in ipairs(marks) do
        if mark.virt_lines then
          for _, line in ipairs(mark.virt_lines) do
            lines[#lines + 1] = { padding, line[#line] }
          end
        elseif mark.virt_text then
          lines[#lines + 1] = { padding, mark.virt_text[1] }
        end
      end
    end,
  }, { __index = p })
  render_grid(proxy, loc)
  if #lines == 0 then return render_grid(p, loc) end

  local range = p.opts.range
  p:_render {
    {
      row = range[1] - 1,
      col = range[2],
      end_row = range[3] - 1,
      end_col = range[4],
      conceal = p.opts.conceal and '' or nil,
      invalidate = true,
      virt_lines = lines,
    },
  }
end

function M.setup()
  if installed then return end
  local placement = require 'snacks.image.placement'
  local terminal = require 'snacks.image.terminal'
  local state, render_grid = placement.state, placement.render_grid
  placement.state = function(p)
    local result = state(p)
    if #result.wins > 0 and terminal.env().placeholders then
      local kind, indent = math_kind(p)
      if kind then
        local width, height = dimensions(p, result.wins, terminal.size(), kind, indent)
        if width then
          result.loc.width, result.loc.height = width, height
          if kind == 'bullet' then result.loc.math_bullet_indent = indent end
        end
      end
    end
    return result
  end
  placement.render_grid = function(p, loc)
    if loc.math_bullet_indent then return render_bullet(p, loc, render_grid) end
    return render_grid(p, loc)
  end
  installed = true
end

return M
