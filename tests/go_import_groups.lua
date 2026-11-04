-- Run: nvim --headless -u NONE -i NONE -l tests/go_import_groups.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local normalizer = require("config.go_import_groups")
local formatting = dofile("lua/plugins/formatting.lua")[1].opts
local function lines(text)
  return vim.split(text, "\n", { plain = true })
end

local cases = {
  {
    name = "grouped imports and whitespace-only separators",
    input = 'package p\n\nimport (\n\n "fmt"\n \t\n "strings"\n\n)\n\nvar X = 1\n',
    expected = 'package p\n\nimport (\n "fmt"\n "strings"\n)\n\nvar X = 1\n',
  },
  {
    name = "comments and blank lines within multiline comments",
    input = [[package p

import (
 // Standard library.
 "fmt" // output

 /* Keep this text.

    And its blank line. */
 "strings"

)

// Outside imports.

var X = 1
]],
    expected = [[package p

import (
 // Standard library.
 "fmt" // output
 /* Keep this text.

    And its blank line. */
 "strings"
)

// Outside imports.

var X = 1
]],
  },
  {
    name = "multiple import declarations and cgo preamble",
    input = 'package p\n\n/*\n#include <stdlib.h>\n\n*/\nimport "C"\n\nimport (\n "fmt"\n\n "strings"\n)\n\nimport (\n\n "os"\n)\n',
    expected = 'package p\n\n/*\n#include <stdlib.h>\n\n*/\nimport "C"\n\nimport (\n "fmt"\n "strings"\n)\n\nimport (\n "os"\n)\n',
  },
  { name = "no imports and trailing blank lines", input = "package p\n\nvar X = 1\n\n" },
  { name = "single import", input = 'package p\n\nimport "fmt"' },
  { name = "invalid syntax", input = 'package p\nimport (\n "fmt"\n\n' },
}

local function through_callback(input)
  local calls, output = 0, nil
  formatting.formatters.normalize_go_import_groups.format(nil, nil, input, function(err, result)
    assert(not err, vim.inspect(err))
    calls = calls + 1
    output = result
  end)
  assert(calls == 1, "callback must run exactly once")
  return output
end

for _, case in ipairs(cases) do
  local input = lines(case.input)
  local original = vim.deepcopy(input)
  local actual = normalizer.normalize(input)
  assert(table.concat(actual, "\n") == (case.expected or case.input), case.name .. ": " .. vim.inspect(actual))
  assert(vim.deep_equal(input, original), case.name .. ": input mutated")
  assert(vim.deep_equal(normalizer.normalize(actual), actual), case.name .. ": not idempotent")
  assert(vim.deep_equal(through_callback(input), actual), case.name .. ": callback output differs")
end

local failures = {
  {
    name = "missing parser",
    get_parser = function()
      error("parser unavailable")
    end,
  },
  {
    name = "parsing error",
    get_parser = function()
      return {
        parse = function()
          error("parse failed")
        end,
      }
    end,
  },
  {
    name = "empty tree list",
    get_parser = function()
      return {
        parse = function()
          return {}
        end,
      }
    end,
  },
  {
    name = "query creation error",
    query = function()
      error("query failed")
    end,
  },
  {
    name = "query traversal error",
    query = function()
      return {
        iter_captures = function()
          error("traversal failed")
        end,
      }
    end,
  },
}
for _, failure in ipairs(failures) do
  local get_parser, query = vim.treesitter.get_string_parser, vim.treesitter.query.parse
  vim.treesitter.get_string_parser = failure.get_parser or get_parser
  vim.treesitter.query.parse = failure.query or query
  local input = lines(cases[1].input)
  local original = vim.deepcopy(input)
  local ok, err = pcall(function()
    assert(normalizer.normalize(input) == input, failure.name .. ": must return original input")
    assert(through_callback(input) == input, failure.name .. ": callback must preserve input")
    assert(vim.deep_equal(input, original), failure.name .. ": input mutated")
  end)
  vim.treesitter.get_string_parser, vim.treesitter.query.parse = get_parser, query
  assert(ok, err)
end

-- Exercise the configured custom stages followed by the real formatter binaries.
local goimports = vim.fn.exepath("goimports")
local gofumpt = vim.fn.exepath("gofumpt")
if gofumpt == "" then
  local mason = vim.fn.stdpath("data") .. "/mason/bin/gofumpt"
  gofumpt = vim.fn.executable(mason) == 1 and mason or ""
end
if goimports ~= "" and gofumpt ~= "" then
  local function pipeline(source)
    local current = lines(source)
    for _, name in ipairs(formatting.formatters_by_ft.go) do
      local formatter = formatting.formatters[name]
      if formatter.format then
        formatter.format(nil, nil, current, function(err, result)
          assert(not err, vim.inspect(err))
          current = result
        end)
      else
        local command = name == "goimports" and { goimports, "-local", "example.com/project" }
          or { gofumpt, "-modpath", "example.com/project" }
        local result = vim.system(command, { stdin = table.concat(current, "\n") .. "\n", text = true }):wait()
        assert(result.code == 0, result.stderr)
        current = lines(result.stdout:sub(1, -2))
      end
    end
    return table.concat(current, "\n")
  end
  local input =
    'package p\nimport (\n "strings"\n\n "fmt"\n)\ntype Store interface { Delete(); Get(); Add() }\nfunc F() { fmt.Println(strings.TrimSpace(" x ")) }'
  local output = pipeline(input)
  assert(output:find("Add%(%)") < output:find("Get%(%)"), "CRUD ordering lost")
  assert(output:find("Get%(%)") < output:find("Delete%(%)"), "CRUD ordering lost")
  local tree = vim.treesitter.get_string_parser(output .. "\n", "go"):parse()[1]
  assert(not tree:root():has_error(), "pipeline emitted invalid Go")
  assert(pipeline(output) == output, "full pipeline is not idempotent")
  print("Full formatter pipeline passed")
else
  print("Skipped full pipeline: goimports or gofumpt unavailable")
end
print("Passed " .. #cases .. " import fixtures, callback checks, and " .. #failures .. " failure cases")
