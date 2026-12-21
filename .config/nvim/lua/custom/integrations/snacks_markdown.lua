-- Keep automatic equations and diagrams in step with render-markdown's preview switch.
local M = {}
local attached = setmetatable({}, { __mode = 'v' })
local installed = false

local function enabled(buf)
  local markdown = package.loaded['render-markdown']
  return not markdown or markdown.get(buf)
end

local function follows_preview(kind) return kind == 'math' or kind == 'chart' end

function M.sync(buf)
  local instance = attached[buf]
  if not instance or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= 'markdown' then return end
  local show = enabled(buf)
  if show == instance.markdown_preview_enabled then return end
  instance.markdown_preview_enabled = show
  if show then
    -- Reuse Snacks' debounced refresh instead of starting another discovery pass.
    vim.api.nvim_exec_autocmds('BufWinEnter', { group = 'snacks.image.inline.' .. buf, buffer = buf })
  else
    for id, image in pairs(instance.imgs) do
      if follows_preview(image.opts.type) then
        image:close()
        instance.imgs[id] = nil
      end
    end
  end
end

function M.setup()
  if installed then return end
  local doc = require 'snacks.image.doc'
  local inline = require 'snacks.image.inline'
  local new, find_visible = inline.new, doc.find_visible
  inline.new = function(buf)
    local instance = new(buf)
    instance.markdown_preview_enabled = enabled(buf)
    attached[buf] = instance
    return instance
  end
  doc.find_visible = function(buf, cb)
    return find_visible(buf, function(matches)
      if not vim.api.nvim_buf_is_valid(buf) then return cb {} end
      -- Read the switch after async discovery so stale results can't restore previews.
      if vim.bo[buf].filetype == 'markdown' and not enabled(buf) then
        matches = vim.tbl_filter(function(match) return not follows_preview(match.type) end, matches)
      end
      cb(matches)
    end)
  end
  installed = true
end

return M
