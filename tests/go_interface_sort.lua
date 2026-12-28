-- Run: nvim --headless -u NONE -i NONE -l tests/go_interface_sort.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local sorter = require("config.go_interface_sort")
local function lines(text)
  return vim.split(text, "\n", { plain = true })
end

local cases = {
  {
    name = "Expanded CRUD groups and identifier boundaries",
    input = [[package p
type Store interface { UpsertUser(); Setup(); SaveUser(); Listen(); GetÉtat(); Get_user(); Get2FA(); Address(); DeleteUser(); SetUser(); ListUsers(); ReadUser(); LoadUser(); GetURL(); FetchUser(); InsertUser(); CreateUser(); Add() }]],
    expected = [[package p
type Store interface { Add(); CreateUser(); InsertUser(); FetchUser(); GetURL(); LoadUser(); ReadUser(); ListUsers(); SetUser(); DeleteUser(); Address(); Get2FA(); Get_user(); GetÉtat(); Listen(); SaveUser(); Setup(); UpsertUser() }]],
  },
  {
    name = "CRUD groups, alphabetical ties, and unmatched methods",
    input = "package p\ntype Store interface { Zed(); Delete(); Set(); Search(); Find(); CreateZ(); Add(); CreateA(); Alpha() }",
    expected = "package p\ntype Store interface { Add(); CreateA(); CreateZ(); Find(); Search(); Set(); Delete(); Alpha(); Zed() }",
  },
  {
    name = "documentation, multiline signatures, and trailing comments",
    input = [[package p
type Store interface {
  // Delete removes a record.
  Delete(id string) error // deletion
  /* Get reads a record. */
  Get(
    id string,
  ) (string, error) // lookup
}]],
    expected = [[package p
type Store interface {
  /* Get reads a record. */
  Get(
    id string,
  ) (string, error) // lookup
  // Delete removes a record.
  Delete(id string) error // deletion
}]],
  },
  {
    name = "embedded interfaces, constraints, and standalone section comments",
    input = [[package p
type Store interface {
  Delete()
  Get()
  Embedded
  Update()
  Add()
  ~int | ~string
  Set()
  Search()
  // Separate section.

  Remove()
  Fetch()
}]],
    expected = [[package p
type Store interface {
  Get()
  Delete()
  Embedded
  Add()
  Update()
  ~int | ~string
  Search()
  Set()
  // Separate section.

  Fetch()
  Remove()
}]],
  },
  {
    name = "multiple and nested interfaces, Unicode, and unrelated declarations",
    input = [[package p
type A interface { Delete(); Get(interface { Z(); Add() }) }
type B interface { Écrire(); Add() }
type S struct { Z int; A int }
func Z() {}
func (s S) A() {}]],
    expected = [[package p
type A interface { Get(interface { Add(); Z() }); Delete() }
type B interface { Add(); Écrire() }
type S struct { Z int; A int }
func Z() {}
func (s S) A() {}]],
  },
  { name = "invalid source", input = "package p\ntype X interface { Delete( }" },
  { name = "empty interface", input = "package p\ntype X interface {}" },
  { name = "final blank line", input = "package p\ntype X interface { Get() }\n" },
  {
    name = "inline comment sharing a semicolon is preserved safely",
    input = "package p\ntype X interface { Delete(); /* tail */ Get() }",
  },
}

for _, case in ipairs(cases) do
  local actual = sorter.sort(lines(case.input))
  assert(table.concat(actual, "\n") == (case.expected or case.input), case.name .. ": " .. vim.inspect(actual))
  assert(vim.deep_equal(sorter.sort(actual), actual), case.name .. ": not idempotent")
  if case.expected then
    local parser = vim.treesitter.get_string_parser(table.concat(actual, "\n") .. "\n", "go")
    assert(not parser:parse()[1]:root():has_error(), case.name .. ": invalid output")
  end
end

local original = vim.treesitter.get_string_parser
local function unavailable_parser()
  error("parser unavailable")
end
vim.treesitter.get_string_parser = unavailable_parser
local input = lines(cases[1].input)
local ok, err = pcall(sorter.sort, input)
assert(not ok and tostring(err):find("parser unavailable", 1, true), "missing parser must report an error")
assert(table.concat(input, "\n") == cases[1].input, "parser failure mutated input")
vim.treesitter.get_string_parser = original
print("Passed " .. #cases .. " sorting fixtures, idempotence, and missing-parser checks")
