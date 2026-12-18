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
      local struct_symbols = { "class", "function", "method", "struct", "interface" }
      vim.keymap.set("n", "<space>ff", tsb.find_files, { desc = "Telescope: Find files" })
      vim.keymap.set("n", "<space>fh", tsb.help_tags, { desc = "Telescope: Help tags" })
      vim.keymap.set("n", "<space>o", function()
        tsb.lsp_document_symbols({ symbols = struct_symbols })
      end, { desc = "Telescope: File outline (classes/functions)" })
      vim.keymap.set("n", "<space>O", function()
        tsb.lsp_dynamic_workspace_symbols({ symbols = struct_symbols })
      end, { desc = "Telescope: Workspace outline (classes/functions)" })

      require("config.telescope.multigrep").setup()
    end,
  },
}
