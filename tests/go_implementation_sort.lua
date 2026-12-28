-- Run: nvim --headless -u NONE -i NONE -l tests/go_implementation_sort.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.ignorecase = true
local sorter = require("config.go_implementation_sort")

local cases = {
  {
    name = "Expanded CRUD groups and identifier boundaries",
    input = [[package p

func UpsertUser() {}
func Setup() {}
func SaveUser() {}
func Listen() {}
func GetÉtat() {}
func Get_user() {}
func Get2FA() {}
func Address() {}
func DeleteUser() {}
func SetUser() {}
func ListUsers() {}
func ReadUser() {}
func LoadUser() {}
func GetURL() {}
func FetchUser() {}
func InsertUser() {}
func CreateUser() {}
func Add() {}]],
    expected = [[package p

func Add() {}
func CreateUser() {}
func InsertUser() {}
func FetchUser() {}
func GetURL() {}
func LoadUser() {}
func ReadUser() {}
func ListUsers() {}
func SetUser() {}
func DeleteUser() {}
func Address() {}
func Get2FA() {}
func Get_user() {}
func GetÉtat() {}
func Listen() {}
func SaveUser() {}
func Setup() {}
func UpsertUser() {}]],
  },
  {
    name = "CRUD order and complete function blocks",
    input = [[package p

// Delete removes a record.
func Delete() {} // deletion

func Zed() {}
func Set() {}
func Search() {}

/* Find reads a record. */
func Find[T any](value T) T {
	return value
} /* lookup
continues */

func CreateZ() {}
func Add() {}
func CreateA() {}
func Alpha() {}]],
    expected = [[package p

func Add() {}

func CreateA() {}
func CreateZ() {}
/* Find reads a record. */
func Find[T any](value T) T {
	return value
} /* lookup
continues */

func Search() {}

func Set() {}
// Delete removes a record.
func Delete() {} // deletion
func Alpha() {}
func Zed() {}]],
  },
  {
    name = "receiver grouping, section comments, and intervening declarations",
    input = [[package p
func (s (Store[T])) Delete() {}
func (* /* pointer */ (Store[U])) Add() {}
func (x Other) Delete() {}
func (x *Other) Get() {}
func (s Store[T]) AddLater() {}
func Delete() {}
func Get() {}
// Section heading.

// DeleteMore deletes another record.
func DeleteMore() {}
func AddMore() {}
var boundary int
func DeleteLast() {}
func GetLast() {}]],
    expected = [[package p
func Get() {}
func Delete() {}
func (* /* pointer */ (Store[U])) Add() {}
func (s Store[T]) AddLater() {}
func (s (Store[T])) Delete() {}
func (x *Other) Get() {}
func (x Other) Delete() {}
// Section heading.

func AddMore() {}
// DeleteMore deletes another record.
func DeleteMore() {}
var boundary int
func GetLast() {}
func DeleteLast() {}]],
  },
  {
    name = "constructors, exported API, receiver methods, and helpers",
    input = [[package p
func zHelper() {}
func (s *Service) validate() {}
func (s *Service) Delete() {}
// authUser resolves the user.
func authUser() {}
func (s Service) GetLatest() {}
func List() {}
func newService() {}
func Newsletter() {}
func (s *Service) addCache() {}
func (s *Service) Add() {}
func NewService() {}
func Évaluer() {}
func évaluer() {}
func ǅelta() {}
func 𝐀lpha() {}]],
    expected = [[package p
func NewService() {}
func newService() {}
func List() {}
func Newsletter() {}
func Évaluer() {}
func 𝐀lpha() {}
func (s *Service) Add() {}
func (s Service) GetLatest() {}
func (s *Service) Delete() {}
func (s *Service) addCache() {}
func (s *Service) validate() {}
// authUser resolves the user.
func authUser() {}
func zHelper() {}
func évaluer() {}
func ǅelta() {}]],
  },
  {
    name = "program entry point divides sections",
    input = [[package main
func zHelper() {}
func main() {}
func zOther() {}
func aOther() {}]],
    expected = [[package main
func zHelper() {}
func main() {}
func aOther() {}
func zOther() {}]],
  },
  {
    name = "init, bodyless declarations, directives, and shared lines stay in place",
    input = [[package p
func DeleteFirst() {}
func init() {}
func AddAfterInit() {}
func external()
func Delete() {}
// Do not inline this function.
//go:noinline
func Zed() {}
func Add() {}
func DeleteShared() {}; func AddShared() {}
func DeleteSuffix() {}; /* tail */
func GetLast() {}]],
  },
  {
    name = "compiler directive across a blank line",
    input = [[package p
//go:noinline

func Delete() {}
func DeleteMore() {}
func Add() {}]],
    expected = [[package p
//go:noinline

func Delete() {}
func Add() {}
func DeleteMore() {}]],
  },
  {
    name = "line directive inside a body",
    input = [[package p
func Delete() {
//line elsewhere.go:20
}
func Add() {}]],
  },
  {
    name = "generator directive inside a raw string divides sections",
    input = [[package p
func Delete() {}
func Format() { _ = `
//go:generate echo hello
` }
func Add() {}]],
  },
  {
    name = "inline line directive",
    input = [[package p
func Delete() { /*line elsewhere.go:20:1*/ }
func Add() {}]],
  },
  {
    name = "line directive text inside a string and final blank line",
    input = "package p\nfunc Delete() { _ = `//line elsewhere.go:20` }\nfunc Add() {}\n",
    expected = "package p\nfunc Add() {}\nfunc Delete() { _ = `//line elsewhere.go:20` }\n",
  },
  { name = "malformed input", input = "package p\nfunc Delete() {}\nfunc Add( {}" },
  { name = "empty input", input = "" },
}

for _, case in ipairs(cases) do
  local input = vim.split(case.input, "\n", { plain = true })
  local output = sorter.sort(input)
  assert(table.concat(output, "\n") == (case.expected or case.input), case.name .. ": " .. vim.inspect(output))
  assert(vim.deep_equal(sorter.sort(output), output), case.name .. ": not idempotent")
end

print("Passed " .. #cases .. " Go implementation sorting fixtures and idempotence checks")
