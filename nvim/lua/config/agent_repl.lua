-- Send review context to a persistent terminal without pressing Enter.
local M = {}

local state = {
  buf = nil,
  win = nil,
  job_id = nil,
}

local comment_ns = vim.api.nvim_create_namespace("agent_repl_review_comments")
local comments = {}

local function default_harness()
  return vim.env.NVIM_REVIEWER or "agy"
end

local function available(name)
  if vim.fn.executable("nvim-reviewer") == 0 then
    vim.notify("Missing nvim-reviewer launcher. Activate Home Manager first.", vim.log.levels.ERROR)
    return false
  end
  if (name ~= "agy" and name ~= "codex") or vim.fn.executable(name) == 0 then
    vim.notify("Reviewer unavailable: " .. name .. ". Use <Space>aC to choose another.", vim.log.levels.ERROR)
    return false
  end
  return true
end

local function get_cmd()
  if not state.selection and vim.g.agent_repl_cmd ~= nil then
    return vim.g.agent_repl_cmd, "custom"
  end
  local name = state.selection or default_harness()
  if available(name) then
    return { "nvim-reviewer", name }, name
  end
end

local function is_buf_alive()
  return state.buf ~= nil
      and vim.api.nvim_buf_is_valid(state.buf)
      and state.job_id ~= nil
      and vim.fn.jobwait({ state.job_id }, 0)[1] == -1
end

local function is_win_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

local function open_right_split(buf)
  local width = math.max(50, math.floor(vim.o.columns * 0.42))
  vim.cmd("botright " .. width .. "vsplit")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].winfixbuf = true
  state.win = win
  return win
end

--- Ensure the Agent REPL is running and visible. Returns (job_id, spawned_now).
local function ensure_open()
  if is_buf_alive() then
    if is_win_open() then
      vim.api.nvim_set_current_win(state.win)
    else
      open_right_split(state.buf)
    end
    return state.job_id, false
  end

  local cmd, name = get_cmd()
  if not cmd then return nil, false end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  open_right_split(buf)

  -- Buffer-local terminal ergonomics (overrides global `<esc><esc>` close):
  -- - Single `<Esc>` still goes to the reviewer (cancel streaming / close popups).
  -- - Double `<Esc><Esc>` enters Normal mode (scroll/yank the reviewer output).
  -- - `<C-w>h` jumps straight left to your code without needing `<C-\><C-n>`.
  vim.keymap.set("t", "<Esc><Esc>", [[<C-\><C-n>]], { buffer = buf, desc = "Agent REPL: Terminal normal mode" })
  vim.keymap.set("t", "<C-w>h", [[<C-\><C-n><C-w>h]], { buffer = buf, desc = "Agent REPL: Jump left to code" })
  vim.keymap.set("t", "<C-w><C-h>", [[<C-\><C-n><C-w>h]], { buffer = buf, desc = "Agent REPL: Jump left to code" })
  vim.keymap.set("n", "-", function()
    local prev = vim.fn.win_getid(vim.fn.winnr("#"))
    local target = (prev ~= 0 and prev ~= state.win and vim.api.nvim_win_is_valid(prev) and vim.api.nvim_win_get_buf(prev) ~= state.buf)
        and prev
        or nil
    if not target then
      for _, w in ipairs(vim.api.nvim_list_wins()) do
        if w ~= state.win and vim.api.nvim_win_get_buf(w) ~= state.buf then
          target = w
          break
        end
      end
    end
    if not target then
      vim.notify("agent_repl: no code window to open Oil in", vim.log.levels.WARN)
      return
    end
    vim.api.nvim_set_current_win(target)
    vim.cmd("Oil")
  end, { buffer = buf, desc = "Agent REPL: Redirect Oil to code pane" })

  local ok, job_id = pcall(vim.fn.jobstart, cmd, {
    term = true,
    on_exit = function()
      vim.schedule(function()
        if state.buf == buf then
          state.job_id = nil
        end
      end)
    end,
  })

  if not ok or job_id <= 0 then
    vim.api.nvim_win_close(state.win, true)
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.notify("agent_repl: failed to start `" .. name .. "`", vim.log.levels.ERROR)
    return nil, false
  end

  state.active = name
  state.buf = buf
  state.job_id = job_id
  return job_id, true
end

function M.pick()
  vim.ui.select({ "agy", "codex" }, {
    prompt = "Reviewer harness",
    format_item = function(name)
      return name .. (name == default_harness() and " (default)" or "")
          .. (is_buf_alive() and state.active == name and " (running)" or "")
    end,
  }, function(name)
    if not name then return end
    if not is_buf_alive() or name ~= state.active then
      if not available(name) then return end
      if is_buf_alive() then
        local prompt = "Close the " .. state.active .. " conversation and start " .. name .. "?"
        if vim.fn.confirm(prompt, "&Switch\n&Cancel", 2) ~= 1 then return end
        vim.api.nvim_buf_delete(state.buf, { force = true })
      end
    end
    state.selection = name
    if ensure_open() then vim.cmd("startinsert") end
  end)
end

function M.toggle()
  if is_win_open() then
    vim.api.nvim_win_hide(state.win)
    state.win = nil
    return
  end

  local job_id = ensure_open()
  if job_id then
    vim.cmd("startinsert")
  end
end

local function build_ref(start_line, end_line)
  local name = vim.api.nvim_buf_get_name(0)
  if name == "" then
    vim.notify("agent_repl: current buffer has no file path", vim.log.levels.WARN)
    return nil
  end
  local rel = vim.fn.fnamemodify(name, ":.")
  if start_line == end_line then
    return string.format("@%s#L%d", rel, start_line)
  end
  return string.format("@%s#L%d-L%d", rel, start_line, end_line)
end

local function send_payload(payload, on_sent, still_pending)
  if not payload then
    return
  end
  local job_id, spawned_now = ensure_open()
  if not job_id then
    return
  end

  local function deliver()
    if still_pending and not still_pending() then return end
    if state.job_id == job_id and is_buf_alive() then
      local ok, bytes = pcall(vim.fn.chansend, job_id, payload)
      if not ok or bytes ~= #payload then
        vim.notify("Reviewer input failed", vim.log.levels.ERROR)
        return
      end
      if on_sent then on_sent() end
      if is_win_open() then
        vim.api.nvim_set_current_win(state.win)
        vim.cmd("startinsert")
      end
    end
  end

  if spawned_now then
    -- Give newly spawned TUI a moment to initialize its input prompt.
    vim.defer_fn(deliver, 800)
  else
    deliver()
  end
end

function M.send_visual()
  local l1 = vim.fn.line("v")
  local l2 = vim.fn.line(".")
  if l1 > l2 then
    l1, l2 = l2, l1
  end
  local ref = build_ref(l1, l2)
  local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
  vim.api.nvim_feedkeys(esc, "nx", false)
  if ref then
    send_payload(ref .. " ")
  end
end

function M.send_line()
  local line = vim.fn.line(".")
  local ref = build_ref(line, line)
  if ref then
    send_payload(ref .. " ")
  end
end

local function queue_comment(bufnr, ref, mark_line)
  if not ref then
    return
  end

  local existing, existing_idx
  for idx, item in ipairs(comments) do
    if item.bufnr == bufnr and item.ref == ref then
      existing, existing_idx = item, idx
      break
    end
  end

  local prompt = existing
      and ("Edit comment (" .. ref .. ", clear to delete): ")
      or ("Review comment (" .. ref .. "): ")

  vim.ui.input({ prompt = prompt, default = existing and existing.text or "" }, function(input)
    if input == nil then
      return
    end

    local text = vim.trim(input)
    if existing then
      if text == "" then
        if vim.api.nvim_buf_is_valid(bufnr) then
          pcall(vim.api.nvim_buf_del_extmark, bufnr, comment_ns, existing.ext_id)
        end
        table.remove(comments, existing_idx)
        vim.notify(string.format("Removed comment (%s)", ref), vim.log.levels.INFO)
        return
      end

      existing.text = text
      vim.api.nvim_buf_set_extmark(bufnr, comment_ns, mark_line - 1, 0, {
        id = existing.ext_id,
        virt_text = { { "  [review] " .. text, "DiagnosticWarn" } },
        virt_text_pos = "eol",
      })
      vim.notify(string.format("Updated comment (%s)", ref), vim.log.levels.INFO)
      return
    end

    if text == "" then
      return
    end

    local ext_id = vim.api.nvim_buf_set_extmark(bufnr, comment_ns, mark_line - 1, 0, {
      virt_text = { { "  [review] " .. text, "DiagnosticWarn" } },
      virt_text_pos = "eol",
    })
    table.insert(comments, {
      ref = ref,
      text = text,
      bufnr = bufnr,
      ext_id = ext_id,
    })
    vim.notify(string.format("Queued comment #%d (%s)", #comments, ref), vim.log.levels.INFO)
  end)
end

function M.add_comment_visual()
  local bufnr = vim.api.nvim_get_current_buf()
  local l1 = vim.fn.line("v")
  local l2 = vim.fn.line(".")
  if l1 > l2 then
    l1, l2 = l2, l1
  end
  local ref = build_ref(l1, l2)
  local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
  vim.api.nvim_feedkeys(esc, "nx", false)
  queue_comment(bufnr, ref, l1)
end

function M.add_comment_file()
  local bufnr = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then
    vim.notify("agent_repl: current buffer has no file path", vim.log.levels.WARN)
    return
  end
  local rel = vim.fn.fnamemodify(name, ":.")
  queue_comment(bufnr, "@" .. rel, 1)
end

local function clear_comments(snapshot)
  for i = #comments, 1, -1 do
    local item = comments[i]
    if not snapshot or snapshot[item] == item.text then
      table.remove(comments, i)
      if vim.api.nvim_buf_is_valid(item.bufnr) then
        pcall(vim.api.nvim_buf_del_extmark, item.bufnr, comment_ns, item.ext_id)
      end
    end
  end
end

function M.clear_comments()
  clear_comments()
end

function M.comment_count()
  return #comments
end

function M.send_comments()
  if #comments == 0 then
    vim.notify("agent_repl: no queued review comments", vim.log.levels.INFO)
    return
  end

  local lines = { "Please address these review comments:" }
  local snapshot = {}
  for idx, item in ipairs(comments) do
    snapshot[item] = item.text
    table.insert(lines, string.format("%d. %s: %s", idx, item.ref, item.text))
  end
  local payload = table.concat(lines, "\n") .. " "

  -- A second send or an explicit clear may have consumed this batch during startup.
  send_payload(payload, function() clear_comments(snapshot) end, function()
    for _, item in ipairs(comments) do
      if snapshot[item] then return true end
    end
    return false
  end)
end

function M.setup()
  vim.keymap.set("n", "<space>aC", M.pick, { desc = "Agent REPL: Choose reviewer" })
  vim.keymap.set("n", "<space>ac", M.toggle, { desc = "Agent REPL: Toggle right split" })
  vim.keymap.set("x", "<space>as", M.send_visual, { desc = "Agent REPL: Send visual range" })
  vim.keymap.set("n", "<space>as", M.send_line, { desc = "Agent REPL: Send current line" })
  vim.keymap.set("x", "<space>am", M.add_comment_visual, { desc = "Agent REPL: Queue comment on selection" })
  vim.keymap.set("n", "<space>am", M.add_comment_file, { desc = "Agent REPL: Queue comment on whole file" })
  vim.keymap.set("n", "<space>aS", M.send_comments, { desc = "Agent REPL: Send queued review comments" })
end

return M
