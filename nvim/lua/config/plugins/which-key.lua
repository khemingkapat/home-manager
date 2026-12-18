return {
  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts = {
      delay = 600,
      spec = {
        { "<space>a", group = "Agent REPL" },
        { "<space>c", group = "LSP Calls" },
        { "<space>d", group = "Diff / Review" },
        { "<space>f", group = "Find / Format" },
        { "<space>g", group = "LSP Goto" },
        { "<space>h", group = "Git Hunks" },
        { "<space>s", group = "Split / Terminal" },
        { "gr",       group = "LSP (built-in)" },
      },
    },
    keys = {
      {
        "<space>?",
        function()
          require("which-key").show({ global = false })
        end,
        desc = "Buffer Local Keymaps (which-key)",
      },
    },
  },
}
