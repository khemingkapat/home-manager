-- Lightweight iron.nvim-style Agent REPL bridge (zero external plugins).
-- Opens a CLI agent (`agy` by default, or `pi` via `vim.g.agent_repl_cmd`) in a
-- right vertical terminal split and sends `@path/to/file#Lstart-Lend` references
-- via `vim.fn.chansend` without pressing Enter so you can type your question.

local M = {}

local state = {
  buf = nil,
  win = nil,
  job_id = nil,
}

local DEFAULT_REVIEW_PROMPT = table.concat({
  "You are my code review companion in a Neovim side pane.",
  "I will send you @file#Lstart-Lend snippets from my editor; explain what that code does in plain English.",
  "Stay read-only unless I explicitly ask you to edit files.",
  "Acknowledge in one line and wait for my first snippet.",
}, " ")

local function get_cmd()
  if vim.g.agent_repl_cmd ~= nil then
    return vim.g.agent_repl_cmd
  end
  local prompt = vim.g.agent_repl_prompt or DEFAULT_REVIEW_PROMPT
  return { "agy", "-i", prompt }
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

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  open_right_split(buf)

  -- Buffer-local terminal ergonomics (overrides global `<esc><esc>` close):
  -- - Single `<Esc>` still goes to `agy` (cancel streaming / close popups).
  -- - Double `<Esc><Esc>` enters Normal mode (scroll/yank `agy` output).
  -- - `<C-w>h` jumps straight left to your code without needing `<C-\><C-n>`.
  vim.keymap.set("t", "<Esc><Esc>", [[<C-\><C-n>]], { buffer = buf, desc = "Agent REPL: Terminal normal mode" })
  vim.keymap.set("t", "<C-w>h", [[<C-\><C-n><C-w>h]], { buffer = buf, desc = "Agent REPL: Jump left to code" })
  vim.keymap.set("t", "<C-w><C-h>", [[<C-\><C-n><C-w>h]], { buffer = buf, desc = "Agent REPL: Jump left to code" })

  local cmd = get_cmd()
  local job_id = vim.fn.jobstart(cmd, {
    term = true,
    on_exit = function()
      vim.schedule(function()
        if state.buf == buf then
          state.job_id = nil
        end
      end)
    end,
  })

  if job_id <= 0 then
    vim.notify("agent_repl: failed to start `" .. tostring(cmd) .. "`", vim.log.levels.ERROR)
    return nil, false
  end

  state.buf = buf
  state.job_id = job_id
  return job_id, true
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
    return string.format("@%s#L%d ", rel, start_line)
  end
  return string.format("@%s#L%d-L%d ", rel, start_line, end_line)
end

local function send_payload(payload)
  if not payload then
    return
  end
  local job_id, spawned_now = ensure_open()
  if not job_id then
    return
  end

  local function deliver()
    if is_buf_alive() then
      vim.fn.chansend(job_id, payload)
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
  local payload = build_ref(l1, l2)
  local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
  vim.api.nvim_feedkeys(esc, "nx", false)
  send_payload(payload)
end

function M.send_line()
  local line = vim.fn.line(".")
  send_payload(build_ref(line, line))
end

function M.setup()
  vim.keymap.set("n", "<space>ac", M.toggle, { desc = "Agent REPL: Toggle right split" })
  vim.keymap.set("x", "<space>as", M.send_visual, { desc = "Agent REPL: Send visual range" })
  vim.keymap.set("n", "<space>as", M.send_line, { desc = "Agent REPL: Send current line" })
end

return M
