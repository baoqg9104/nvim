local config_path

-- Match only a standalone directive before the package declaration.
local function has_integration_tests(root)
  if not root or root == "" or not (vim.uv.fs_stat(root .. "/go.mod") or vim.uv.fs_stat(root .. "/go.work")) then
    return false
  end

  local ok, result = pcall(function()
    return vim
      .system({
        "rg",
        "--no-config",
        "--no-require-git",
        "--quiet",
        "--multiline",
        "--type-add=gotest:*_test.go",
        "--type=gotest",
        "--glob=!**/{vendor,node_modules,generated,gen,testdata}/**",
        [[\A(?:[ \t]*(?://[^\n]*)?\r?\n|[ \t]*/\*([^*]|\*+[^*/])*\*+/[ \t]*\r?\n)*[ \t]*//go:build[ \t]+integration[ \t]*\r?\n]],
        ".",
      }, { cwd = root })
      :wait(1000)
  end)
  return ok and result.code == 0
end

local function configure_build_tags(_, config)
  if not has_integration_tests(config.root_dir) then
    return
  end

  local settings = config.settings.gopls
  local flags = vim.deepcopy(settings.buildFlags or {})
  settings.buildFlags = flags
  for i, flag in ipairs(flags) do
    if flag:match("^%-tags=") or flags[i - 1] == "-tags" then
      local tags = flag:gsub("^%-tags=", "")
      if not vim.tbl_contains(vim.split(tags, "[,%s]+"), "integration") then
        flags[i] = flag .. (tags == "" and "" or ",") .. "integration"
      end
      return
    end
  end
  table.insert(flags, "-tags=integration")
end

return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        gopls = { before_init = configure_build_tags },
      },
    },
  },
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
            config_path = config
            return true
          end,
          cmd = function()
            return require("config.golangci_lint").executable()
          end,
          args = {
            "run",
            function()
              return "--config=" .. config_path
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
