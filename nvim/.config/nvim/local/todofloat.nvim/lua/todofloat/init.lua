-- todofloat: a tiny per-project todo list in a floating window.
--
-- Todos are stored as markdown checkboxes in
--   ~/.local/share/nvim/todos/<project>-<hash>.md
-- (never inside the project). Project = git root, else cwd.
local M = {}

M.opts = {
  dir = vim.fn.stdpath("data") .. "/todos",
  width = 0.5,
  height = 0.5,
  border = "rounded",
}

local ns = vim.api.nvim_create_namespace("todofloat")
local state = {} -- { buf, win, path, name }

local OPEN = "^(%s*[-*] )%[ %]"
local DONE = "^(%s*[-*] )%[[xX]%]"

-- project / storage ------------------------------------------------------

local function project()
  local root = vim.fs.root(0, ".git") or vim.uv.cwd()
  local name = vim.fn.fnamemodify(root, ":t")
  vim.fn.mkdir(M.opts.dir, "p")
  local path = M.opts.dir .. "/" .. name .. "-" .. vim.fn.sha256(root):sub(1, 8) .. ".md"
  return path, name
end

local function read(path)
  if vim.fn.filereadable(path) == 0 then
    return {}
  end
  return vim.fn.readfile(path)
end

local function save()
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf)) then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
  -- drop empty / checkbox-only lines
  lines = vim.tbl_filter(function(l)
    return l:match("%S") and not l:match("^%s*[-*] %[.%]%s*$")
  end, lines)
  vim.fn.writefile(lines, state.path)
end

-- rendering --------------------------------------------------------------

local function counts(lines)
  local done, total = 0, 0
  for _, l in ipairs(lines) do
    if l:match(DONE) then
      done, total = done + 1, total + 1
    elseif l:match(OPEN) then
      total = total + 1
    end
  end
  return done, total
end

local function render()
  local buf = state.buf
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  for i, l in ipairs(lines) do
    local pre = l:match(DONE)
    if pre then
      vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #pre + 3, hl_group = "TodoFloatDoneBox" })
      vim.api.nvim_buf_set_extmark(buf, ns, i - 1, #pre + 3, { end_col = #l, hl_group = "TodoFloatDone" })
    else
      pre = l:match(OPEN)
      if pre then
        vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #pre + 3, hl_group = "TodoFloatBox" })
      end
    end
  end
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    local done, total = counts(lines)
    vim.api.nvim_win_set_config(state.win, {
      title = (" Todos · %s  %d/%d "):format(state.name, done, total),
      title_pos = "center",
    })
  end
end

-- actions ----------------------------------------------------------------

local function toggle_line()
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local l = vim.api.nvim_get_current_line()
  if l:match(OPEN) then
    l = l:gsub("%[ %]", "[x]", 1)
  elseif l:match(DONE) then
    l = l:gsub("%[[xX]%]", "[ ]", 1)
  elseif l:match("%S") then
    l = "- [ ] " .. vim.trim(l)
  else
    return
  end
  vim.api.nvim_buf_set_lines(0, lnum - 1, lnum, false, { l })
end

local function new_todo(above)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local cur = vim.api.nvim_get_current_line()
  -- empty buffer: reuse the single blank line
  if vim.api.nvim_buf_line_count(0) == 1 and not cur:match("%S") then
    vim.api.nvim_buf_set_lines(0, 0, 1, false, { "- [ ] " })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
  else
    local at = above and lnum - 1 or lnum
    vim.api.nvim_buf_set_lines(0, at, at, false, { "- [ ] " })
    vim.api.nvim_win_set_cursor(0, { at + 1, 0 })
  end
  vim.cmd("startinsert!")
end

local function clear_done()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local keep = vim.tbl_filter(function(l)
    return not l:match(DONE)
  end, lines)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, keep)
end

-- <CR> in insert mode continues the list; on an empty todo it ends it
local function insert_cr()
  local l = vim.api.nvim_get_current_line()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  if l:match("^%s*[-*] %[.%]%s*$") then
    vim.api.nvim_set_current_line("")
    vim.cmd("stopinsert")
    return
  end
  if l:match(OPEN) or l:match(DONE) then
    -- split at cursor; the rest of the line becomes a new todo
    local before, after = l:sub(1, col), l:sub(col + 1)
    vim.api.nvim_buf_set_lines(0, row - 1, row, false, { before, "- [ ] " .. after })
    vim.api.nvim_win_set_cursor(0, { row + 1, 6 })
    return
  end
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "n", false)
end

-- window -----------------------------------------------------------------

function M.close()
  save()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win = nil
end

function M.open()
  local path, name = project()
  -- reuse buffer if same project, else start fresh
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf) and state.path == path) then
    if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
      vim.api.nvim_buf_delete(state.buf, { force = true })
    end
    state.buf = vim.api.nvim_create_buf(false, true)
    state.path, state.name = path, name
    local b = state.buf
    vim.bo[b].bufhidden = "hide"
    vim.bo[b].filetype = "todofloat"
    vim.b[b].completion = false
    vim.bo[b].autoindent = false
    vim.bo[b].smartindent = false
    vim.bo[b].cindent = false
    vim.bo[b].indentexpr = ""
    vim.api.nvim_buf_set_lines(b, 0, -1, false, read(path))

    local function map(mode, lhs, rhs, desc, extra)
      vim.keymap.set(mode, lhs, rhs, vim.tbl_extend("force", { buffer = b, nowait = true, desc = desc }, extra or {}))
    end
    map("n", "<CR>", toggle_line, "Toggle todo")
    map("n", "x", toggle_line, "Toggle todo")
    map("n", "o", function() new_todo(false) end, "New todo below")
    map("n", "O", function() new_todo(true) end, "New todo above")
    map("n", "a", function() new_todo(false) end, "New todo below")
    map("n", "X", clear_done, "Clear done todos")
    map("n", "q", M.close, "Close todos")
    map("n", "<Esc>", M.close, "Close todos")
    map("i", "<CR>", insert_cr, "Next todo")

    vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, { buffer = b, callback = render })
    vim.api.nvim_create_autocmd({ "InsertLeave", "TextChanged" }, { buffer = b, callback = save })
    vim.api.nvim_create_autocmd("WinLeave", { buffer = b, callback = M.close })
  end

  local width = math.floor(vim.o.columns * M.opts.width)
  local height = math.floor(vim.o.lines * M.opts.height)
  state.win = vim.api.nvim_open_win(state.buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = M.opts.border,
    title = " Todos ",
    title_pos = "center",
    footer = " o new · ⏎/x toggle · X clear done · q close ",
    footer_pos = "center",
  })
  vim.wo[state.win].cursorline = true
  vim.wo[state.win].wrap = true
  render()

  -- empty list: drop straight into typing the first todo
  local lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
  if #lines == 1 and lines[1] == "" then
    new_todo(false)
  end
end

function M.toggle()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    M.close()
  else
    M.open()
  end
end

-- add a todo without opening the window
function M.add()
  vim.ui.input({ prompt = "New todo: " }, function(text)
    if not text or not text:match("%S") then
      return
    end
    local path = project()
    local item = "- [ ] " .. vim.trim(text)
    if state.buf and vim.api.nvim_buf_is_valid(state.buf) and state.path == path then
      vim.api.nvim_buf_set_lines(state.buf, -1, -1, false, { item })
      save()
      render()
    else
      local lines = read(path)
      table.insert(lines, item)
      vim.fn.writefile(lines, path)
    end
    vim.notify("Added: " .. vim.trim(text), vim.log.levels.INFO, { title = "Todos" })
  end)
end

function M.setup(opts)
  M.opts = vim.tbl_deep_extend("force", M.opts, opts or {})
  local function hl()
    vim.api.nvim_set_hl(0, "TodoFloatBox", { link = "Special", default = true })
    vim.api.nvim_set_hl(0, "TodoFloatDoneBox", { link = "DiagnosticOk", default = true })
    local c = vim.api.nvim_get_hl(0, { name = "Comment", link = false })
    vim.api.nvim_set_hl(0, "TodoFloatDone", { fg = c.fg, strikethrough = true, default = true })
  end
  hl()
  vim.api.nvim_create_autocmd("ColorScheme", { callback = hl })
  vim.api.nvim_create_user_command("Todos", M.toggle, { desc = "Toggle project todos" })
  vim.api.nvim_create_user_command("TodoAdd", M.add, { desc = "Add a project todo" })
end

return M
