return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      local ts = require("nvim-treesitter")
      ts.install({
        "bash",
        "c",
        "json",
        "lua",
        "markdown",
        "markdown_inline",
        "nix",
        "python",
        "query",
        "sql",
        "toml",
        "vim",
        "vimdoc",
        "yaml",
      })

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
        { "aa", "@parameter.outer", "Outer parameter" },
        { "ia", "@parameter.inner", "Inner parameter" },
        { "af", "@function.outer", "Outer function" },
        { "if", "@function.inner", "Inner function" },
        { "ac", "@class.outer", "Outer class" },
        { "ic", "@class.inner", "Inner class" },
        { "ii", "@conditional.inner", "Inner conditional" },
        { "ai", "@conditional.outer", "Outer conditional" },
        { "il", "@loop.inner", "Inner loop" },
        { "al", "@loop.outer", "Outer loop" },
      }

      for _, map in ipairs(select_keymaps) do
        vim.keymap.set({ "x", "o" }, map[1], function()
          require("nvim-treesitter-textobjects.select").select_textobject(map[2], "textobjects")
        end, { desc = "Treesitter: " .. map[3] })
      end
    end,
  },
}
