-- Run: NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/go_format.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/conform.nvim")
local conform = require("conform")
local opts = dofile("lua/plugins/formatting.lua")[1].opts
opts.log_level = vim.log.levels.OFF
conform.setup(opts)
dofile("lua/config/autocmds.lua")

local golangci = require("config.golangci_lint")
local root = vim.fn.tempname()
local function write(path, lines)
  assert(vim.fn.writefile(lines, root .. path) == 0)
end
vim.fn.mkdir(root .. "/project/sub", "p")
vim.fn.mkdir(root .. "/standalone/sub", "p")
root = assert(vim.uv.fs_realpath(root))
write("/project/go.mod", { "module example.com/project", "go 1.23" })
write("/standalone/go.mod", { "module example.com/standalone", "go 1.23" })
local config = root .. "/project/sub/.golangci.yaml"
local project_config = {
  'version: "2"',
  "formatters:",
  "  enable: [gofumpt]",
  "  settings:",
  "    gofumpt:",
  "      extra:",
  "        group-params: true",
}
write("/project/sub/.golangci.yaml", project_config)

local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(buf)
vim.bo[buf].filetype = "go"
local original_notify = vim.notify
local original_executable = golangci.executable
local function lint_command(...)
  local command = { original_executable(), ... }
  local result = vim.system(command, { text = true }):wait(5000)
  assert(result.code == 0, result.stderr)
  return result.stdout
end

local function enabled(command, ...)
  local output = vim.json.decode(lint_command(command, "--json", ...))
  local names = vim.tbl_map(function(entry)
    return entry.name
  end, output.Enabled)
  table.sort(names)
  return names
end

local messages
local function capture_notification(message)
  messages[#messages + 1] = message
end
vim.notify = capture_notification

local function format(directory, lines, range)
  messages = {}
  vim.api.nvim_buf_set_name(buf, root .. directory .. "/input.go")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local calls, failure = 0, nil
  conform.format({ bufnr = buf, range = range, quiet = true }, function(err)
    calls, failure = calls + 1, err
  end)
  assert(calls == 1, "format callback must run exactly once")
  return failure, vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

local ok, err = xpcall(function()
  local input = {
    "package p",
    "",
    "type Store interface {",
    "\tDelete()",
    "\tGet()",
    "}",
    "",
    "func Delete() {}",
    "func Get(a int, b int) {}",
  }
  local failure, sorted = format("/standalone/sub", input)
  assert(not failure, failure)
  assert(sorted[4] == "\tGet()" and sorted[8] == "func Get(a int, b int) {}", vim.inspect(sorted))

  local formatted
  failure, formatted = format("/project/sub", input)
  assert(not failure, failure)
  local output = table.concat(formatted, "\n")
  assert(output:find("func Get(a, b int)", 1, true), output)
  assert(output:find("func Get", 1, true) < output:find("func Delete", 1, true), output)

  failure, formatted = format("/project/sub", input, { start = { 1, 0 }, ["end"] = { #input, 0 } })
  assert(not failure, failure)
  output = table.concat(formatted, "\n")
  assert(output:find("func Get(a, b int)", 1, true), output)
  assert(output:find("func Delete", 1, true) < output:find("func Get", 1, true), output)
  assert(formatted[4] == "\tDelete()", output)

  write("/project/sub/.golangci.yaml", { 'version: "invalid"' })
  failure, formatted = format("/project/sub", input)
  assert(failure and failure:find("golangci%-lint"), tostring(failure))
  assert(vim.deep_equal(formatted, input), "a formatting error applied partial edits")
  assert(messages[1] and messages[1]:find("Go formatting failed", 1, true), vim.inspect(messages))
  write("/project/sub/.golangci.yaml", project_config)

  local function missing_executable()
    return ""
  end
  golangci.executable = missing_executable
  failure, formatted = format("/project/sub", input)
  assert(failure and failure:find("was not found", 1, true), tostring(failure))
  assert(vim.deep_equal(formatted, input))
  golangci.executable = original_executable

  vim.bo[buf].modified = false
  vim.cmd.GoLintConfig()
  assert(vim.api.nvim_buf_get_name(0) == config, vim.api.nvim_buf_get_name(0))
  assert(not vim.bo.modified, "existing project config was edited")
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), project_config))
  local project_makefile = root .. "/project/Makefile"
  assert(vim.fn.filereadable(project_makefile) == 1, "existing config did not get a Makefile")
  local recipes = { lint = "run", ["lint-fix"] = "run", fmt = "fmt", ["fmt-check"] = "fmt" }
  local flags = { ["lint-fix"] = " --fix", ["fmt-check"] = " --diff" }
  for target, subcommand in pairs(recipes) do
    local result = vim
      .system({ "make", "-n", target, "GOLANGCI_LINT=/test path/golangci-lint" }, {
        cwd = root .. "/project",
        text = true,
      })
      :wait(5000)
    assert(result.code == 0, result.stderr)
    local expected = '"/test path/golangci-lint" '
      .. subcommand
      .. " --config 'sub/.golangci.yaml'"
      .. (flags[target] or "")
      .. " ./..."
    assert(vim.trim(result.stdout) == expected, vim.inspect(result.stdout))
  end
  local custom_recipe = { ".PHONY: custom", "custom:", "\ttrue" }
  write("/project/Makefile", custom_recipe)
  vim.cmd.GoLintConfig()
  assert(vim.deep_equal(vim.fn.readfile(project_makefile), custom_recipe), "existing Makefile changed")

  vim.api.nvim_buf_set_name(buf, root .. "/standalone/sub/input.go")
  vim.api.nvim_set_current_buf(buf)
  local created = root .. "/standalone/.golangci.yml"
  local note = "# Project-specific note"
  local draft = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(draft, created)
  vim.api.nvim_buf_set_lines(draft, 0, -1, false, { note })
  vim.cmd.GoLintConfig()
  assert(vim.api.nvim_buf_get_name(0) == created)
  assert(vim.bo.modified and vim.fn.filereadable(created) == 0)
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(draft, 0, -1, false), { note }))
  local makefile = root .. "/standalone/Makefile"
  assert(not vim.uv.fs_lstat(makefile), "Makefile created before the config was saved")
  vim.bo[draft].modified = false

  local make_draft = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(make_draft, makefile)
  vim.api.nvim_buf_set_lines(make_draft, 0, -1, false, custom_recipe)
  vim.api.nvim_set_current_buf(buf)
  vim.cmd.GoLintConfig()
  assert(vim.api.nvim_buf_get_name(0) == created)
  assert(not vim.bo.modified and vim.fn.filereadable(created) == 1)
  assert(not vim.uv.fs_lstat(makefile), "unsaved Makefile was written")
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(make_draft, 0, -1, false), custom_recipe))
  vim.api.nvim_buf_delete(make_draft, { force = true })
  vim.cmd.GoLintConfig()
  assert(vim.fn.filereadable(makefile) == 1, "saved config did not get a Makefile")
  local make_lines = vim.fn.readfile(makefile)
  local starter = vim.fn.readfile(created)
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), starter))
  assert(vim.tbl_contains(starter, '      module-path: "example.com/standalone"'), vim.inspect(starter))
  assert(vim.tbl_contains(starter, '        - "example.com/standalone/"'), vim.inspect(starter))
  assert(not table.concat(starter, "\n"):find("extra-rules:", 1, true))
  lint_command("config", "verify", "--config", created)
  local linters = enabled("linters", "--config", created)
  assert(#linters == 48 and vim.tbl_contains(linters, "wsl_v5") and not vim.tbl_contains(linters, "funcorder"))
  assert(
    vim.deep_equal(enabled("formatters", "--config", created), { "gci", "gofumpt", "goimports", "golines", "swaggo" })
  )

  vim.api.nvim_buf_set_lines(draft, -1, -1, false, { note })
  vim.api.nvim_set_current_buf(buf)
  vim.cmd.GoLintConfig()
  assert(vim.api.nvim_get_current_buf() == draft and vim.bo.modified)
  assert(
    vim.deep_equal(vim.api.nvim_buf_get_lines(draft, 0, -1, false), vim.list_extend(vim.deepcopy(starter), { note }))
  )
  assert(vim.deep_equal(vim.fn.readfile(created), starter), "repeat invocation changed the saved config")
  assert(vim.deep_equal(vim.fn.readfile(makefile), make_lines), "repeat invocation changed the Makefile")

  failure, formatted = format("/standalone/sub", { "package p", "", "func Get(a int, b int) {}" })
  assert(not failure, failure)
  output = table.concat(formatted, "\n")
  assert(output:find("func Get(a, b int)", 1, true), output)

  vim.fn.mkdir(root .. "/short", "p")
  write("/short/go.mod", { 'module "short-app"', "go 1.23" })
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, root .. "/short/input.go")
  vim.cmd.GoLintConfig()
  local short_config = root .. "/short/.golangci.yml"
  local short = vim.fn.readfile(short_config)
  assert(vim.tbl_contains(short, '      module-path: "short-app"'))
  assert(vim.tbl_contains(short, '        - "short-app/"'))
  lint_command("config", "verify", "--config", short_config)

  local grouped = {
    "package p",
    "",
    "import (",
    '\t"fmt"',
    "",
    '\t"example.com/client"',
    "",
    '\t"short-app/config"',
    '\trepo "short-app/repository"',
    ")",
    "",
    "func run() { fmt.Println(client.Name, config.Name, repo.Name) }",
  }
  local misplaced = {
    "package p",
    "",
    "import (",
    '\t"fmt"',
    "",
    '\t"short-app/config"',
    "",
    '\t"example.com/client"',
    "",
    '\trepo "short-app/repository"',
    ")",
    "",
    "func run() { fmt.Println(client.Name, config.Name, repo.Name) }",
  }
  failure, formatted = format("/short", misplaced)
  assert(not failure, failure)
  assert(vim.deep_equal(formatted, grouped), vim.inspect(formatted))
  failure, formatted = format("/short", formatted)
  assert(not failure, failure)
  assert(vim.deep_equal(formatted, grouped), vim.inspect(formatted))

  vim.fn.mkdir(root .. "/write-failure", "p")
  write("/write-failure/go.mod", { "module example.com/write-failure", "go 1.23" })
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_name(buf, root .. "/write-failure/input.go")
  local original_write = vim.uv.fs_write
  local function partial_write(file, contents, offset)
    assert(type(contents) == "string")
    return original_write(file, contents:sub(1, 10), offset)
  end
  vim.uv.fs_write = partial_write
  messages = {}
  local command_ok, command_error = pcall(vim.cmd.GoLintConfig)
  vim.uv.fs_write = original_write
  assert(command_ok, command_error)
  assert(not vim.uv.fs_lstat(root .. "/write-failure/.golangci.yml"), "partial config was left on disk")
  assert(messages[1] and messages[1]:find("Incomplete write.", 1, true), vim.inspect(messages))
end, debug.traceback)
vim.notify = original_notify
golangci.executable = original_executable
vim.fn.delete(root, "rf")
assert(ok, err)
print("Passed Go project formatting, declaration sorting, and config setup checks")
