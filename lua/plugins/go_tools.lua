return {
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      opts.ensure_installed = vim.tbl_filter(function(tool)
        return tool ~= "goimports" and tool ~= "gofumpt"
      end, opts.ensure_installed or {})
    end,
  },
  {
    "mfussenegger/nvim-lint",
    opts = {
      linters = {
        golangcilint = {
          condition = function(ctx)
            local golangci = require("config.golangci_lint")
            local config = ctx.filename ~= "" and golangci.project(ctx.dirname)
            if not config or vim.fn.filereadable(ctx.filename) ~= 1 then
              vim.diagnostic.reset(require("lint").get_namespace("golangcilint"), 0)
              return false
            end
            local linter = require("lint").linters.golangcilint
            linter.cwd = ctx.dirname
            linter.config_path = config
            return true
          end,
          cmd = function()
            return require("config.golangci_lint").executable()
          end,
          args = {
            "run",
            function()
              return "--config=" .. require("lint").linters.golangcilint.config_path
            end,
            "--output.json.path=stdout",
            "--output.text.path=",
            "--output.tab.path=",
            "--output.html.path=",
            "--output.checkstyle.path=",
            "--output.code-climate.path=",
            "--output.junit-xml.path=",
            "--output.teamcity.path=",
            "--output.sarif.path=",
            "--issues-exit-code=0",
            "--show-stats=false",
            "--path-mode=abs",
            ".",
          },
        },
      },
    },
  },
}
