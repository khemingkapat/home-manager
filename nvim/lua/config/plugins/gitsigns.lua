local active_base = "HEAD~1"
local active_label = "HEAD~1"

local function sys(cmd, timeout_ms)
  local res = vim.system(cmd, { text = true }):wait(timeout_ms or 3000)
  if res.code ~= 0 then
    return nil
  end
  return vim.trim(res.stdout or "")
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

local function open_review(base, label)
  local gs = require("gitsigns")
  local cfg = require("gitsigns.config").config
  active_base = base
  active_label = label
  gs.change_base(base, true)
  gs.toggle_linehl(true)
  cfg.show_deleted = true
  require("telescope.builtin").find_files({
    prompt_title = "Changed Files (" .. label .. ")",
    find_command = { "git", "diff", "--name-only", base, "HEAD" },
  })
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
        desc = "Diff: Smart review (open PR vs main, else since last signed)",
      },
      {
        "<space>dV",
        function()
          open_review("HEAD~1", "HEAD~1")
        end,
        desc = "Diff: Review latest commit (HEAD~1)",
      },
      {
        "<space>dr",
        function()
          local gs = require("gitsigns")
          local cfg = require("gitsigns.config").config
          local enabling = not (cfg.linehl or cfg.show_deleted)
          if enabling then
            gs.change_base(active_base, true)
            gs.toggle_linehl(true)
            cfg.show_deleted = true
            vim.notify("gitsigns: review mode ON (" .. active_label .. ")", vim.log.levels.INFO)
          else
            gs.reset_base(true)
            gs.toggle_linehl(false)
            cfg.show_deleted = false
            vim.notify("gitsigns: review mode OFF (working tree)", vim.log.levels.INFO)
          end
        end,
        desc = "Diff: Toggle inline review mode (active base <-> working tree)",
      },
    },
  },
}
