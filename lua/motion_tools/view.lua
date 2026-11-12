local M = { ns = vim.api.nvim_create_namespace("motion_tools"), windows = {} }

function M.highlights()
  for name, link in pairs({
    Match = "Search",
    Current = "CurSearch",
    Lens = "Comment",
  }) do
    vim.api.nvim_set_hl(0, "MotionTools" .. name, { default = true, link = link })
  end
  vim.api.nvim_set_hl(0, "MotionToolsLabel", {
    default = true,
    fg = "#1f2335",
    bg = "#ff79c6",
    bold = true,
    ctermfg = 235,
    ctermbg = 212,
  })
end

function M.clear()
  M.windows = {}
  for _, field in ipairs({ "prompt_win" }) do
    if M[field] and vim.api.nvim_win_is_valid(M[field]) then
      vim.api.nvim_win_close(M[field], true)
    end
    M[field] = nil
  end
  vim.cmd("redraw!")
end

function M.prompt(text)
  if not M.prompt_buf or not vim.api.nvim_buf_is_valid(M.prompt_buf) then
    M.prompt_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.prompt_buf].bufhidden = "wipe"
  end
  vim.api.nvim_buf_set_lines(M.prompt_buf, 0, -1, false, { text })
  local config = {
    relative = "editor",
    row = math.max(0, vim.o.lines - vim.o.cmdheight - 2),
    col = 0,
    width = math.max(1, math.min(vim.o.columns, vim.fn.strdisplaywidth(text))),
    height = 1,
    style = "minimal",
    border = "none",
    focusable = false,
    zindex = 80,
  }
  if M.prompt_win and vim.api.nvim_win_is_valid(M.prompt_win) then
    vim.api.nvim_win_set_config(M.prompt_win, config)
  else
    M.prompt_win = vim.api.nvim_open_win(M.prompt_buf, false, config)
    vim.wo[M.prompt_win].wrap = false
    vim.wo[M.prompt_win].winhighlight = "Normal:Question"
  end
  vim.cmd("redraw!")
end

function M.show(matches, prefix, labels, live, hl_group)
  M.windows = {}
  for _, match in ipairs(matches) do
    if not labels or match.label:sub(1, #prefix) == prefix then
      local rows = M.windows[match.win] or {}
      M.windows[match.win] = rows
      local marks = rows[match.row] or {}
      rows[match.row] = marks
      marks[#marks + 1] = {
        match = match,
        label = live and match.live_label or labels and match.label:sub(#prefix + 1) or nil,
        after = live,
        hl_group = hl_group,
      }
    end
  end
  vim.cmd("redraw!")
end

-- Ancestors often share a boundary. Combine their keys at that position so
-- every range remains identifiable instead of overwriting earlier labels.
function M.syntax(matches, prefix)
  local preview, boundaries = {}, {}
  local function boundary(match, row, col, side)
    local id = table.concat({ match.win, row, col }, ":")
    local item = boundaries[id]
    if not item then
      item = { match = { row = row, col = col }, starts = {}, ends = {} }
      boundaries[id] = item
      local rows = M.windows[match.win] or {}
      M.windows[match.win] = rows
      rows[row] = rows[row] or {}
      rows[row][#rows[row] + 1] = item
    end
    local label = match.label:sub(#prefix + 1)
    if side == "starts" then
      -- Ancestors arrive innermost first; shared starts read outermost first.
      table.insert(item.starts, 1, label)
    else
      item.ends[#item.ends + 1] = label
    end
  end
  for _, match in ipairs(matches) do
    if match.label:sub(1, #prefix) == prefix then
      preview = { match }
      break
    end
  end
  M.show(preview, "", false, false, "Visual")
  for _, match in ipairs(matches) do
    if match.label:sub(1, #prefix) == prefix then
      boundary(match, match.row, match.col, "starts")
      local pos = require("motion_tools.match").end_pos(match)
      boundary(match, pos[1] - 1, pos[2], "ends")
    end
  end
  for _, item in pairs(boundaries) do
    local labels, seen = {}, {}
    for _, label in ipairs(vim.list_extend(item.starts, item.ends)) do
      if not seen[label] then
        labels[#labels + 1], seen[label] = label, true
      end
    end
    item.label = table.concat(labels)
  end
  vim.cmd("redraw!")
end

M.highlights()
vim.api.nvim_set_decoration_provider(M.ns, {
  on_win = function(_, win)
    return M.windows[win] ~= nil
  end,
  on_line = function(_, win, buf, row)
    for _, item in ipairs((M.windows[win] or {})[row] or {}) do
      local match = item.match
      local opts = { ephemeral = true, priority = 200 }
      if match.end_row and (match.end_row > row or match.end_col > match.col) then
        opts.end_row, opts.end_col = match.end_row, match.end_col
        opts.hl_group = item.hl_group or "MotionToolsMatch"
      end
      if item.label and item.label ~= "" then
        if item.after then
          vim.api.nvim_buf_set_extmark(buf, M.ns, match.end_row, match.end_col, {
            ephemeral = true,
            priority = 201,
            virt_text = { { item.label, "MotionToolsLabel" } },
            virt_text_pos = "overlay",
            hl_mode = "replace",
          })
        else
          opts.virt_text = { { item.label, "MotionToolsLabel" } }
          opts.virt_text_pos = "overlay"
          opts.hl_mode = "replace"
        end
      end
      vim.api.nvim_buf_set_extmark(buf, M.ns, row, match.col, opts)
    end
  end,
})

return M
