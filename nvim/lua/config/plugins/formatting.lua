-- Global formatters (installed via home.nix) + LSP fallback.
-- Project-specific formatters can be added in a project's `.nvim.lua`, e.g.:
--   require("conform").formatters_by_ft.python = { "ruff_format" }
return {
  {
    "stevearc/conform.nvim",
    event = { "BufWritePre" },
    cmd = { "ConformInfo" },
    keys = {
      {
        "<space>fm",
        function()
          require("conform").format({ async = true, lsp_format = "fallback" })
        end,
        mode = "",
        desc = "Format buffer",
      },
    },
    opts = {
      formatters_by_ft = {
        nix = { "nixpkgs_fmt" },
      },
      default_format_opts = {
        lsp_format = "fallback",
      },
      format_on_save = {
        timeout_ms = 500,
        lsp_format = "fallback",
      },
    },
  },
}
