return {
  {
    "nvim-telescope/telescope.nvim",
    dependencies = {
      "nvim-lua/plenary.nvim",
      { "nvim-telescope/telescope-fzf-native.nvim", build = "make" },
    },
    config = function()
      local telescope = require("telescope")
      telescope.setup({
        pickers = {
          find_files = {
            layout_strategy = "bottom_pane",
            layout_config = {
              height = 0.5,
              width = 0.8,
            },
          },
          help_tags = { theme = "ivy" },
        },
      })

      pcall(telescope.load_extension, "fzf")

      local tsb = require("telescope.builtin")
      vim.keymap.set("n", "<space>ff", tsb.find_files, { desc = "Telescope: Find files" })
      vim.keymap.set("n", "<space>fh", tsb.help_tags, { desc = "Telescope: Help tags" })
      vim.keymap.set("n", "<space>o", tsb.lsp_document_symbols, { desc = "Telescope: Document symbols (TOC)" })

      require("config.telescope.multigrep").setup()
    end,
  },
}
