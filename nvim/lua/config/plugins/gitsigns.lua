local review_state = {
  key = nil,
  base = "HEAD~1",
  label = "HEAD~1",
  files = {},
  reviewed = {},
}

local function sys(cmd, timeout_ms)
  local res = vim.system(cmd, { text = true }):wait(timeout_ms or 3000)
  if res.code ~= 0 then
    return nil, vim.trim(res.stderr or "")
  end
  return vim.trim(res.stdout or ""), nil
end

local function merge_base(ref)
  return sys({ "git", "merge-base", ref, "HEAD" })
    or sys({ "git", "merge-base", "origin/" .. ref, "HEAD" })
end

local function resolve_smart_base()
  local branch = sys({ "git", "rev-parse", "--abbrev-ref", "HEAD" }) or "main"
  local on_default = (branch == "main" or branch == "master")

  -- 1. On a feature branch with an OPEN non-draft PR: diff against the PR's base branch.
  if not on_default and vim.fn.executable("gh") == 1 then
    local raw = sys({ "gh", "pr", "view", "--json", "state,isDraft,baseRefName" }, 3000)
    if raw and raw ~= "" then
      local ok, pr = pcall(vim.json.decode, raw)
      if ok and type(pr) == "table" and pr.state == "OPEN" and not pr.isDraft and pr.baseRefName then
        local mb = merge_base(pr.baseRefName)
        if mb and mb ~= "" then
          return mb, "PR vs " .. pr.baseRefName
        end
      end
    end
  end

  -- 2. Otherwise: diff all unsigned commits since the most recent signed commit.
  local log_out = sys({ "git", "log", "-n", "50", "--format=%H %G?", "HEAD" })
  if log_out and log_out ~= "" then
    local lines = vim.split(log_out, "\n", { trimempty = true })
    for idx, line in ipairs(lines) do
      local sha, sig = line:match("^(%S+)%s+(%S+)$")
      if sha and sig and sig ~= "N" then
        if idx == 1 then
          return nil, "HEAD is already signed (nothing unreviewed)"
        end
        return sha, "since signed " .. sha:sub(1, 7)
      end
    end
  end

  -- 3. Fallback when no signed commit exists yet.
  if not on_default then
    local mb = merge_base("main") or merge_base("master")
    if mb and mb ~= "" then
      return mb, "branch vs main"
    end
  end
  return "HEAD~1", "HEAD~1"
end

local function count_reviewed()
  local done = 0
  for _, f in ipairs(review_state.files) do
    if review_state.reviewed[f] then
      done = done + 1
    end
  end
  return done, #review_state.files
end

local function set_inline_review(enabled, base)
  local gs = require("gitsigns")
  local cfg = require("gitsigns.config").config
  if enabled then
    gs.change_base(base, true)
    gs.toggle_linehl(true)
    cfg.show_deleted = true
  else
    gs.reset_base(true)
    gs.toggle_linehl(false)
    cfg.show_deleted = false
  end
end

local function sign_head()
  local short_sha = sys({ "git", "rev-parse", "--short", "HEAD" }) or "HEAD"
  local subject = sys({ "git", "show", "-s", "--format=%s", "HEAD" }) or ""
  local done, total = count_reviewed()

  local ok_repl, repl = pcall(require, "config.agent_repl")
  local pending_comments = ok_repl and repl.comment_count() or 0

  local warnings = {}
  if total > 0 and done < total then
    table.insert(warnings, string.format("Only %d/%d files marked reviewed", done, total))
  end
  if pending_comments > 0 then
    table.insert(warnings, string.format("%d queued review comment(s) not sent to agy", pending_comments))
  end

  local header
  if #warnings > 0 then
    header = string.format(
      "WARNING: %s!\nSign HEAD (%s: %s) anyway?",
      table.concat(warnings, "; "),
      short_sha,
      subject
    )
  elseif total > 0 then
    header = string.format(
      "All %d/%d files reviewed.\nSign HEAD (%s: %s)?",
      done,
      total,
      short_sha,
      subject
    )
  else
    header = string.format("Sign HEAD (%s: %s)?", short_sha, subject)
  end

  local choice = vim.fn.confirm(header, "&Yes\n&No", 2)
  if choice ~= 1 then
    vim.notify("Sign-off cancelled", vim.log.levels.INFO)
    return
  end

  -- Run interactively in a small bottom terminal so passphrase-protected
  -- signing keys (`~/.ssh/signing/id_ed25519_signing`) can prompt on the TTY.
  local buf = vim.api.nvim_create_buf(false, true)
  vim.cmd("botright 8split")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"

  vim.fn.jobstart({ "git", "commit", "--amend", "-S", "--no-edit" }, {
    term = true,
    on_exit = function(_, code)
      vim.schedule(function()
        if code == 0 then
          if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
          end
          if vim.api.nvim_buf_is_valid(buf) then
            vim.api.nvim_buf_delete(buf, { force = true })
          end
          local new_sha = sys({ "git", "rev-parse", "--short", "HEAD" }) or "HEAD"
          review_state.key = nil
          review_state.files = {}
          review_state.reviewed = {}
          set_inline_review(false)
          vim.notify("Signed HEAD (" .. new_sha .. ") ✓", vim.log.levels.INFO)
        else
          vim.notify("git sign failed (exit " .. tostring(code) .. ")", vim.log.levels.ERROR)
        end
      end)
    end,
  })
  vim.cmd("startinsert")
end

local function build_finder()
  local finders = require("telescope.finders")
  return finders.new_table({
    results = review_state.files,
    entry_maker = function(file)
      local mark = review_state.reviewed[file] and "[x] " or "[ ] "
      return {
        value = file,
        display = mark .. file,
        ordinal = file,
        path = file,
      }
    end,
  })
end

local function review_title()
  local done, total = count_reviewed()
  return string.format(
    "Review (%s) %d/%d  [<Space> mark | <C-s> sign]",
    review_state.label,
    done,
    total
  )
end

local function open_review(base, label)
  local head_sha = sys({ "git", "rev-parse", "HEAD" }) or "HEAD"
  local diff_out = sys({ "git", "diff", "--name-only", base, "HEAD" })
  local files = diff_out and vim.split(diff_out, "\n", { trimempty = true }) or {}
  if #files == 0 then
    vim.notify("gitsigns: no changed files for " .. label, vim.log.levels.INFO)
    return
  end

  local key = base .. ".." .. head_sha
  if review_state.key ~= key then
    review_state.key = key
    review_state.reviewed = {}
  end
  review_state.base = base
  review_state.label = label
  review_state.files = files

  set_inline_review(true, base)

  local pickers = require("telescope.pickers")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  pickers
    .new({}, {
      prompt_title = review_title(),
      finder = build_finder(),
      previewer = conf.file_previewer({}),
      sorter = conf.generic_sorter({}),
      selection_strategy = "row",
      attach_mappings = function(prompt_bufnr, map)
        local function toggle_current()
          local entry = action_state.get_selected_entry()
          if not entry then
            return
          end
          review_state.reviewed[entry.value] = not review_state.reviewed[entry.value]
          local picker = action_state.get_current_picker(prompt_bufnr)
          picker.prompt_border:change_title(review_title())
          picker:refresh(build_finder(), { reset_prompt = false })
        end

        local function trigger_sign()
          actions.close(prompt_bufnr)
          vim.schedule(sign_head)
        end

        map("i", "<Space>", toggle_current, { nowait = true })
        map("n", "<Space>", toggle_current, { nowait = true })
        map("i", "<C-s>", trigger_sign)
        map("n", "<C-s>", trigger_sign)
        return true
      end,
    })
    :find()
end

return {
  {
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      signs = {
        add = { text = "▎" },
        change = { text = "▎" },
        delete = { text = "" },
        topdelete = { text = "" },
        changedelete = { text = "▎" },
      },
      on_attach = function(bufnr)
        local gs = require("gitsigns")
        local map = function(mode, lhs, rhs, desc)
          vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
        end

        map("n", "]c", function()
          if vim.wo.diff then
            vim.cmd.normal({ "]c", bang = true })
          else
            gs.nav_hunk("next")
          end
        end, "Git: Next hunk")

        map("n", "[c", function()
          if vim.wo.diff then
            vim.cmd.normal({ "[c", bang = true })
          else
            gs.nav_hunk("prev")
          end
        end, "Git: Previous hunk")

        map("n", "<space>hp", gs.preview_hunk_inline, "Git: Preview hunk inline")
        map("n", "<space>hl", gs.toggle_linehl, "Git: Toggle full-line diff highlight")
        map("n", "<space>hb", gs.toggle_current_line_blame, "Git: Toggle line blame")
      end,
    },
    config = function(_, opts)
      require("gitsigns").setup(opts)

      -- Unified 2-color diff: old/replaced lines appear above in red (show_deleted),
      -- and all added/replaced lines appear below in green (same as GitHub unified diff).
      local function set_diff_hl()
        vim.api.nvim_set_hl(0, "GitSignsChange", { link = "GitSignsAdd" })
        vim.api.nvim_set_hl(0, "GitSignsChangeLn", { link = "GitSignsAddLn" })
      end
      set_diff_hl()
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = vim.api.nvim_create_augroup("custom-gitsigns-hl", { clear = true }),
        callback = set_diff_hl,
      })
    end,
    keys = {
      {
        "<space>dv",
        function()
          local base, label = resolve_smart_base()
          if not base then
            vim.notify("gitsigns: " .. label, vim.log.levels.INFO)
            return
          end
          open_review(base, label)
        end,
        desc = "Diff: Smart review checklist (PR vs main, else since last signed)",
      },
      {
        "<space>dV",
        function()
          open_review("HEAD~1", "HEAD~1")
        end,
        desc = "Diff: Latest commit checklist (HEAD~1)",
      },
      {
        "<space>dr",
        function()
          local cfg = require("gitsigns.config").config
          local enabling = not (cfg.linehl or cfg.show_deleted)
          set_inline_review(enabling, review_state.base)
          if enabling then
            vim.notify("gitsigns: review mode ON (" .. review_state.label .. ")", vim.log.levels.INFO)
          else
            vim.notify("gitsigns: review mode OFF (working tree)", vim.log.levels.INFO)
          end
        end,
        desc = "Diff: Toggle inline review mode (active base <-> working tree)",
      },
    },
  },
}
