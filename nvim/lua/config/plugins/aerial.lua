return {
  {
    "stevearc/aerial.nvim",
    dependencies = {
      "nvim-treesitter/nvim-treesitter",
    },
    cmd = { "AerialToggle", "AerialOpen", "AerialNavToggle" },
    keys = {
      { "<space>t", "<cmd>AerialToggle float<CR>", desc = "Aerial: Toggle hierarchical tree (TOC)" },
    },
    opts = {
      backends = { "lsp", "treesitter", "markdown" },
      filter_kind = {
        "Class",
        "Constructor",
        "Enum",
        "Function",
        "Interface",
        "Method",
        "Module",
        "Struct",
      },
      show_guides = true,
      close_on_select = true,
      keymaps = {
        ["<Esc><Esc>"] = "actions.close",
      },
      layout = {
        default_direction = "float",
        max_width = { 60, 0.5 },
        min_width = 30,
      },
      float = {
        relative = "win",
        border = "rounded",
      },
    },
  },
}
