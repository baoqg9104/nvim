local specs = dofile("lua/plugins/go_tools.lua")
local configure
for _, spec in ipairs(specs) do
  if spec[1] == "neovim/nvim-lspconfig" then
    configure = spec.opts.servers.gopls.before_init
  end
end
assert(configure)

local root = vim.fn.tempname()
local function write(path, lines)
  local file = vim.fs.joinpath(root, path)
  vim.fn.mkdir(vim.fs.dirname(file), "p")
  assert(vim.fn.writefile(lines, file) == 0)
end

local function check(dir, flags, expected)
  local original = vim.deepcopy(flags)
  local settings = { gofumpt = true, buildFlags = flags }
  local config = { root_dir = dir, settings = { gopls = settings } }
  configure({}, config)
  configure({}, config)
  assert(vim.deep_equal(settings.buildFlags, expected), vim.inspect(settings))
  assert(settings.gofumpt and vim.deep_equal(flags, original))
end

local system = vim.system
local ok, err = xpcall(function()
  check(nil, nil, nil)
  write("go.mod", { "module example.org/other" })
  check(root, nil, nil)
  local tagged = { "//go:build integration", "", "package p" }
  write(".gitignore", { "ignored/" })
  for _, dir in ipairs({ "vendor", "pkg/vendor", "node_modules", "generated", "gen", "ignored", "testdata" }) do
    write(dir .. "/ignored_test.go", tagged)
  end
  write("ordinary.go", tagged)
  write("late_test.go", { "package p", "//go:build integration" })
  for _, tag in ipairs({ "!integration", "integration && linux", "integration || unit", "integration_extra" }) do
    write("other_test.go", { "//go:build " .. tag, "", "package p" })
    check(root, { "-race" }, { "-race" })
  end

  write("nested/db_test.go", { "// Copyright", "", "//go:build integration", "", "package p" })
  check(root, nil, { "-tags=integration" })
  check(root, { "-race", "-tags=dev" }, { "-race", "-tags=dev,integration" })
  check(root, { "-tags", "dev,unit" }, { "-tags", "dev,unit,integration" })
  check(root, { "-tags=integration,dev" }, { "-tags=integration,dev" })
  write("workspace/go.work", { "go 1.24", "use ./module" })
  write("workspace/module/go.mod", { "module another" })
  write("workspace/module/sample_test.go", tagged)
  check(root .. "/workspace", nil, { "-tags=integration" })

  local function unavailable()
    error("rg unavailable")
  end
  vim.system = unavailable
  check(root, nil, nil)
  local timeout
  local function slow_search()
    return {
      wait = function(_, ms)
        timeout = ms
        return { code = 124 }
      end,
    }
  end
  vim.system = slow_search
  check(root, { "-race" }, { "-race" })
  assert(timeout == 1000)
end, debug.traceback)
vim.system = system
vim.fn.delete(root, "rf")
assert(ok, err)
print("Go build tag checks passed")
