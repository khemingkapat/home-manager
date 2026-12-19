-- Universal LSPs (installed via home.nix) are enabled globally here.
-- Project-specific LSPs (from flake.nix + direnv) are enabled explicitly
-- in each project's `.nvim.lua` (trusted once via `:trust`), e.g.:
--   vim.lsp.enable({ "pyright", "ruff" })
return {
  {
    "neovim/nvim-lspconfig",
    dependencies = {
      {
        "folke/lazydev.nvim",
        ft = "lua",
        opts = {
          library = {
            { path = "${3rd}/luv/library", words = { "vim%.uv" } },
          },
        },
      },
    },
    config = function()
      -- Apply blink.cmp capabilities to every LSP server (global + project .nvim.lua)
      vim.lsp.config("*", {
        capabilities = require("blink.cmp").get_lsp_capabilities(),
      })

      -- Universal LSPs installed in home.nix
      vim.lsp.enable({ "lua_ls", "nil_ls" })

      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("custom-lsp-attach", { clear = true }),
        callback = function(args)
          local map = function(lhs, rhs, desc)
            vim.keymap.set("n", lhs, rhs, { buffer = args.buf, desc = desc })
          end

          local tsb = require("telescope.builtin")
          map("<space>gd", tsb.lsp_definitions, "LSP: Go to definition")
          map("<space>gr", tsb.lsp_references, "LSP: References")
          map("<space>rn", vim.lsp.buf.rename, "LSP: Rename symbol")
          map("<space>em", vim.diagnostic.open_float, "LSP: Show diagnostic")
          map("<space>ci", tsb.lsp_incoming_calls, "LSP: Incoming calls")
          map("<space>co", tsb.lsp_outgoing_calls, "LSP: Outgoing calls")
        end,
      })
    end,
  },
}
