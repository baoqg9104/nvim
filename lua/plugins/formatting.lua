return {
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        go = { "go_pipeline", lsp_format = "never", timeout_ms = 3000 },
      },
      formatters = {
        go_pipeline = {
          format = function(self, ctx, lines, callback)
            require("config.go_format").format(self, ctx, lines, callback)
          end,
          timeout_ms = 3000,
        },
      },
    },
  },
}
