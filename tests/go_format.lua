-- Run: NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/go_format.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/conform.nvim")
local mason = vim.fn.stdpath("data") .. "/mason/bin"
if vim.fn.isdirectory(mason) == 1 then
  vim.env.PATH = mason .. ":" .. vim.env.PATH
end

local conform = require("conform")
local opts = dofile("lua/plugins/formatting.lua")[1].opts
opts.log_level = vim.log.levels.OFF
conform.setup(opts)
local pipeline = require("config.go_format")
local stages = pipeline.stages
assert(
  vim.deep_equal(stages, {
    "sort_go_interface_methods",
    "normalize_go_import_groups",
    "goimports",
    "gofumpt",
  }),
  "stage order changed"
)
assert(opts.formatters_by_ft.go.lsp_format == "never", "Go must not use LSP formatting")

local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/module/sub/nested", "p")
vim.fn.mkdir(root .. "/outside", "p")
vim.fn.writefile({ "module example.com/project", "go 1.20" }, root .. "/module/go.mod")
vim.fn.writefile({ "module example.com/nested", "go 1.21" }, root .. "/module/sub/nested/go.mod")
local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(buf)
vim.bo[buf].filetype = "go"
local original_notify = vim.notify
local original_lsp = require("conform.lsp_format").format
local original_clients = vim.lsp.get_clients
local notifications = {}
vim.notify = function(message, level)
  notifications[#notifications + 1] = { message = message, level = level }
end
require("conform.lsp_format").format = function()
  error("LSP formatting must never be called")
end
vim.lsp.get_clients = function()
  return { {
    supports_method = function()
      return true
    end,
  } }
end

local function format(source, filename)
  notifications = {}
  vim.api.nvim_buf_set_name(buf, filename or root .. "/module/sub/input.go")
  local input = vim.split(source, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, input)
  local calls, failure = 0, nil
  conform.format({ bufnr = buf }, function(err)
    calls, failure = calls + 1, err
  end)
  assert(calls == 1, "format callback must run exactly once")
  return failure, table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

local source = "package p\ntype Store interface { Delete(); Get(); Add() }"
local function expect_failure(stage, cause)
  local err, output = format(source)
  assert(err and err:find(stage, 1, true) and err:find(cause, 1, true), tostring(err))
  assert(output == source, "failed formatting applied partial edits")
  local clear_error = false
  for _, notification in ipairs(notifications) do
    if
      notification.level == vim.log.levels.ERROR
      and notification.message:find(stage, 1, true)
      and notification.message:find(cause, 1, true)
    then
      clear_error = true
    end
  end
  assert(clear_error, "missing clear ERROR notification")
end

local ok, failure = xpcall(function()
  -- Every required stage must be available before the first stage can run.
  for _, missing in ipairs(stages) do
    local saved = conform.formatters[missing]
    conform.formatters[missing] = { inherit = false, command = root .. "/missing-" .. missing }
    local visited = 0
    local pre = vim.api.nvim_create_autocmd("User", {
      pattern = "ConformFormatPre",
      callback = function(event)
        if vim.tbl_contains(stages, event.data.formatter.name) then
          visited = visited + 1
        end
      end,
    })
    expect_failure(missing, "not found")
    assert(visited == 0, "preflight failure ran a stage")
    vim.api.nvim_del_autocmd(pre)
    conform.formatters[missing] = saved
  end

  -- Successive failures must never execute a later stage or commit earlier output.
  local saved = vim.deepcopy(conform.formatters)
  for failed_index, failed in ipairs(stages) do
    local visited = {}
    for index, name in ipairs(stages) do
      local stage_index, stage_name = index, name
      conform.formatters[name] = {
        inherit = false,
        format = function(_, _, lines, callback)
          visited[#visited + 1] = stage_name
          if stage_index == failed_index then
            error("deliberate stage failure")
          end
          callback(nil, vim.list_extend(vim.deepcopy(lines), { "// earlier output" }))
        end,
      }
    end
    expect_failure(failed, "deliberate stage failure")
    assert(vim.deep_equal(visited, vim.list_slice(stages, 1, failed_index)), "pipeline did not stop in order")
  end
  conform.formatters = saved

  local get_parser = vim.treesitter.get_string_parser
  vim.treesitter.get_string_parser = function()
    error("parser unavailable")
  end
  expect_failure(stages[1], "parser unavailable")
  vim.treesitter.get_string_parser = get_parser
  local parse_query = vim.treesitter.query.parse
  vim.treesitter.query.parse = function()
    error("query unavailable")
  end
  expect_failure(stages[2], "query unavailable")
  vim.treesitter.query.parse = parse_query

  local goimports = conform.formatters.goimports
  conform.formatters.goimports = {
    inherit = false,
    command = "/bin/sh",
    args = { "-c", "printf 'deliberate exit failure' >&2; exit 7" },
  }
  expect_failure("goimports", "deliberate exit failure")

  -- Formatting failure is non-throwing and must not prevent the pending write.
  local hook = vim.api.nvim_create_autocmd("BufWritePre", {
    buffer = buf,
    callback = function()
      conform.format({ bufnr = buf })
    end,
  })
  vim.cmd("silent write")
  assert(table.concat(vim.fn.readfile(vim.api.nvim_buf_get_name(buf)), "\n") == source, "save changed failed input")
  vim.api.nvim_del_autocmd(hook)

  conform.formatters.goimports = {
    inherit = false,
    command = "/bin/sleep",
    args = { "1" },
  }
  conform.formatters.go_pipeline.timeout_ms = 50
  expect_failure("goimports", "timeout")
  conform.formatters.go_pipeline.timeout_ms = 3000
  conform.formatters.goimports = goimports

  for _, name in ipairs({ "goimports", "gofumpt" }) do
    assert(conform.get_formatter_info(name, buf).available, name .. " is required for integration tests")
  end
  local basic = 'package p\nimport (\n "strings"\n\n "fmt"\n)\n'
    .. "type Store interface { Delete(); Get(); Add() }\n"
    .. 'func F() { fmt.Println(strings.TrimSpace(" x ")) }'
  local basic_err, formatted = format(basic)
  assert(not basic_err, basic_err)
  local tree = vim.treesitter.get_string_parser(formatted .. "\n", "go"):parse()[1]
  assert(not tree:root():has_error(), "pipeline emitted invalid Go")
  assert(not formatted:find('"fmt"\n\n\t"strings"', 1, true), "import groups were not normalized")
  local repeat_err, repeated = format(formatted)
  assert(not repeat_err and repeated == formatted, "full formatter pipeline is not idempotent")
  local imports = [[package p
import (
 _ "example.com/project"

 _ "example.com/project/pkg"
 _ "example.com/project-extra/pkg"
 _ "example.net/third/pkg"
)
type Store interface { Delete(); Get(); Add() }
//gofumpt:diagnose]]
  local err, output = format(imports)
  assert(not err, err)
  assert(output:find("-lang=go1.20", 1, true), "gofumpt used editor cwd instead of buffer module")
  assert(output:find("-modpath=example.com/project", 1, true), "module path lost")
  assert(output:find('"example.net/third/pkg"\n\n\t_ "example.com/project"', 1, true), "local grouping incorrect")
  assert(
    output:find('"example.com/project-extra/pkg"\n\t_ "example.net/third/pkg"', 1, true),
    "prefix collision grouped as local"
  )
  assert(output:find("Add%(%)") < output:find("Get%(%)"), "CRUD order lost")
  assert(output:find("Get%(%)") < output:find("Delete%(%)"), "CRUD order lost")
  local again, unchanged = format(output)
  assert(not again and unchanged == output, "pipeline is not idempotent")

  local nested_err, nested = format("package p\n//gofumpt:diagnose", root .. "/module/sub/nested/input.go")
  assert(not nested_err, nested_err)
  assert(
    nested:find("-lang=go1.21", 1, true) and nested:find("-modpath=example.com/nested", 1, true),
    "nested module ignored"
  )
  local outside_err, outside = format("package p\n//gofumpt:diagnose", root .. "/outside/input.go")
  assert(not outside_err, outside_err)
  assert(outside:find("-lang=go1 ", 1, true) and outside:match("%-modpath=$"), "outside-module handling failed")
  local ctx = { dirname = root .. "/outside" }
  assert(vim.deep_equal(opts.formatters.goimports.prepend_args(nil, ctx), {}), "outside file got local prefix")
  assert(vim.deep_equal(opts.formatters.gofumpt.prepend_args(nil, ctx), {}), "outside file got module override")
end, debug.traceback)

vim.notify = original_notify
require("conform.lsp_format").format = original_lsp
vim.lsp.get_clients = original_clients
vim.api.nvim_buf_delete(buf, { force = true })
vim.fn.delete(root, "rf")
assert(ok, failure)
print("Passed Go pipeline context, prefix, order, atomicity, notification, save, and failure regressions")
