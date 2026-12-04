return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      local ts = require("nvim-treesitter")
      ts.install({ "c", "lua", "vim", "vimdoc", "query", "markdown", "markdown_inline", "nix", "sql" })

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("custom-treesitter-setup", { clear = true }),
        callback = function(args)
          local max_filesize = 100 * 1024 -- 100 KB
          local ok, stats = pcall((vim.uv or vim.loop).fs_stat, vim.api.nvim_buf_get_name(args.buf))
          if ok and stats and stats.size > max_filesize then
            return
          end

          if pcall(vim.treesitter.start, args.buf) then
            vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
          end
        end,
      })
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    branch = "main",
    config = function()
      require("nvim-treesitter-textobjects").setup({
        select = {
          lookahead = true,
        },
      })

      local select_keymaps = {
        { "aa", "@parameter.outer" },
        { "ia", "@parameter.inner" },
        { "af", "@function.outer" },
        { "if", "@function.inner" },
        { "ac", "@class.outer" },
        { "ic", "@class.inner" },
        { "ii", "@conditional.inner" },
        { "ai", "@conditional.outer" },
        { "il", "@loop.inner" },
        { "al", "@loop.outer" },
      }

      for _, map in ipairs(select_keymaps) do
        vim.keymap.set({ "x", "o" }, map[1], function()
          require("nvim-treesitter-textobjects.select").select_textobject(map[2], "textobjects")
        end)
      end
    end,
  },
}
