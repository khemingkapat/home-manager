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
          local gs = require("gitsigns")
          local cfg = require("gitsigns.config").config
          gs.reset_base(true)
          gs.toggle_linehl(true)
          cfg.show_deleted = true
          require("telescope.builtin").git_status()
        end,
        desc = "Diff: Working tree files (Telescope)",
      },
      {
        "<space>dV",
        function()
          local gs = require("gitsigns")
          local cfg = require("gitsigns.config").config
          gs.change_base("HEAD~1", true)
          gs.toggle_linehl(true)
          cfg.show_deleted = true
          require("telescope.builtin").find_files({
            prompt_title = "Changed Files (HEAD~1..HEAD)",
            find_command = { "git", "diff", "--name-only", "HEAD~1", "HEAD" },
          })
        end,
        desc = "Diff: Review latest commit HEAD~1 (Telescope)",
      },
      {
        "<space>dr",
        function()
          local gs = require("gitsigns")
          local cfg = require("gitsigns.config").config
          local enabling = not (cfg.linehl or cfg.show_deleted)
          if enabling then
            gs.change_base("HEAD~1", true)
            gs.toggle_linehl(true)
            cfg.show_deleted = true
            vim.notify("gitsigns: review mode ON (HEAD~1)", vim.log.levels.INFO)
          else
            gs.reset_base(true)
            gs.toggle_linehl(false)
            cfg.show_deleted = false
            vim.notify("gitsigns: review mode OFF (working tree)", vim.log.levels.INFO)
          end
        end,
        desc = "Diff: Toggle inline review mode (HEAD~1 <-> working tree)",
      },
    },
  },
}
