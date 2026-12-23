-- Run: nvim --headless -u NONE -i NONE -l tests/go_section_comments.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local sections = require("config.go_section_comments")

local function lines(text)
  return vim.split(text, "\n", { plain = true })
end

local cases = {
  {
    name = "mixed groups keep declaration order and documentation",
    input = [[// Package p documents the package.
package p

// Input describes the request.
type Input struct{}

// Result describes the response.
type Result struct{}

// --- Interfaces ---

// Task describes work.
type Task interface { Work() }
type (
  Runner interface { Run() }
  Closer = interface { Close() }
)
type first struct{}
type (
  service struct{}
  Mixed interface { Use() }
)
type last struct{}
var _ Task = (*service)(nil)
func helper() {}
// NewService makes a service.
func NewService() *service { return &service{} }
func (s *service) Delete() {} // keep this comment
func (s *service) Create() {}
func (s *service) setup() {}

// Exported functions

// Lookup finds a service.
func Lookup() *service { return nil }
func anotherHelper() {}
]],
    expected = [[// Package p documents the package.
package p

// -----------------------------------------------------------------------------
// Types

// Input describes the request.
type Input struct{}

// Result describes the response.
type Result struct{}

// -----------------------------------------------------------------------------
// Interfaces

// Task describes work.
type Task interface { Work() }
type (
  Runner interface { Run() }
  Closer = interface { Close() }
)

// -----------------------------------------------------------------------------
// Types

type first struct{}
type (
  service struct{}
  Mixed interface { Use() }
)

// -----------------------------------------------------------------------------
// Types

type last struct{}
var _ Task = (*service)(nil)

// -----------------------------------------------------------------------------
// Unexported functions

func helper() {}

// -----------------------------------------------------------------------------
// Constructors

// NewService makes a service.
func NewService() *service { return &service{} }

// -----------------------------------------------------------------------------
// Methods

func (s *service) Delete() {} // keep this comment
func (s *service) Create() {}

// -----------------------------------------------------------------------------
// Unexported methods

func (s *service) setup() {}

// Exported functions

// Lookup finds a service.
func Lookup() *service { return nil }

// -----------------------------------------------------------------------------
// Unexported functions

func anotherHelper() {}
]],
  },
  {
    name = "grouped types and generated singleton headings remain separate",
    input = [[package p

type (
  Alias = string
  Request[T any] struct { Value T }
)

// Local implementation details.

// -----------------------------------------------------------------------------
// Types

type service struct{}
var _ Interface = (*service)(nil)
]],
    expected = [[package p

// -----------------------------------------------------------------------------
// Types

type (
  Alias = string
  Request[T any] struct { Value T }
)

// Local implementation details.

// -----------------------------------------------------------------------------
// Types

type service struct{}
var _ Interface = (*service)(nil)
]],
  },
  {
    name = "handwritten type headings prevent automatic duplicates",
    input = [[package p

// Types

type First int
type Second string

var boundary int

// -----------------------------------------------------------------------------
// Input types

// Input describes the request.
type Input struct{}
type OtherInput struct{}

// A standalone comment divides the groups.

type lone int
]],
    expected = [[package p

// Types

type First int
type Second string

// -----------------------------------------------------------------------------
// Variables

var boundary int

// -----------------------------------------------------------------------------
// Input types

// Input describes the request.
type Input struct{}
type OtherInput struct{}

// A standalone comment divides the groups.

// -----------------------------------------------------------------------------
// Types

type lone int
]],
  },
  {
    name = "constants, sentinel errors, and exported singleton types",
    input = [[package p

import (
  e "errors"
  "fmt"
  thirdparty "example.org/errors"
)

// Default is the default value.
const Default = 1
const (
  Minimum = 0
  Maximum = 10
)

// ErrRange indicates a value is outside the supported range.
var ErrRange = e.New("outside range")
var (
  errSize, ErrPage = fmt.Errorf("invalid size"), e.New("invalid page")
  ErrOther error = makeOtherError()
)

var (
  ErrMixed = e.New("mixed block")
  counter = 1
)
var ErrThirdParty = thirdparty.New("external package")
var ErrNumber = 3

// Request is a validated request.
type Request struct{}

var boundary int

type service struct{}
var _ Service = (*service)(nil)
]],
    expected = [[package p

import (
  e "errors"
  "fmt"
  thirdparty "example.org/errors"
)

// -----------------------------------------------------------------------------
// Constants

// Default is the default value.
const Default = 1
const (
  Minimum = 0
  Maximum = 10
)

// -----------------------------------------------------------------------------
// Errors

// ErrRange indicates a value is outside the supported range.
var ErrRange = e.New("outside range")
var (
  errSize, ErrPage = fmt.Errorf("invalid size"), e.New("invalid page")
  ErrOther error = makeOtherError()
)

// -----------------------------------------------------------------------------
// Variables

var (
  ErrMixed = e.New("mixed block")
  counter = 1
)
var ErrThirdParty = thirdparty.New("external package")
var ErrNumber = 3

// -----------------------------------------------------------------------------
// Types

// Request is a validated request.
type Request struct{}

// -----------------------------------------------------------------------------
// Variables

var boundary int

// -----------------------------------------------------------------------------
// Types

type service struct{}
var _ Service = (*service)(nil)
]],
  },
  {
    name = "generic singleton struct and singleton alias after interfaces",
    input = [[package p

type reader[T any] interface { Read() T }

// record holds a value.
type record[T any] struct { value T }

func newRecord[T any]() record[T] { return record[T]{} }

type alias = string
]],
    expected = [[package p

// -----------------------------------------------------------------------------
// Interfaces

type reader[T any] interface { Read() T }

// -----------------------------------------------------------------------------
// Types

// record holds a value.
type record[T any] struct { value T }

// -----------------------------------------------------------------------------
// Constructors

func newRecord[T any]() record[T] { return record[T]{} }

// -----------------------------------------------------------------------------
// Types

type alias = string
]],
  },
  {
    name = "handwritten constant and error headings",
    input = [[package p

// Constants

const Limit = 1

// Errors

var ErrInvalid error
]],
  },
  {
    name = "variables and initialization in ordinary packages",
    input = [[package p

type service struct{}
var _ Interface = (*service)(nil)
var (
  _ Other = (*service)(nil)
)

// cache keeps shared state.
var cache int
var hits, misses int

// init prepares shared state.
func init() { cache = 1 }
func init() { hits = 0 }

func (s service) init() {}
]],
    expected = [[package p

// -----------------------------------------------------------------------------
// Types

type service struct{}
var _ Interface = (*service)(nil)
var (
  _ Other = (*service)(nil)
)

// -----------------------------------------------------------------------------
// Variables

// cache keeps shared state.
var cache int
var hits, misses int

// -----------------------------------------------------------------------------
// Initialization

// init prepares shared state.
func init() { cache = 1 }
func init() { hits = 0 }

// -----------------------------------------------------------------------------
// Unexported methods

func (s service) init() {}
]],
  },
  {
    name = "handwritten variable and initialization headings",
    input = [[package p

// Variables

var value int

// Initialization

func init() { value = 1 }
]],
  },
  {
    name = "refresh stale markers and preserve other comments and directives",
    input = [[package main

// --- Constructors ---

func main() {}
func init() {}
func external()

// --- Start of CLI helpers ---

// Compiler directive on the next function.
//go:noinline

func helper() {}

// --- Methods ---
// Keep this doc comment above the declaration.
func create() { _ = `
// --- Interfaces ---

// -----------------------------------------------------------------------------
// Interfaces

` }
]],
    expected = [[package main

// -----------------------------------------------------------------------------
// Entry point

func main() {}

// -----------------------------------------------------------------------------
// Initialization

func init() {}
func external()

// --- Start of CLI helpers ---

// Compiler directive on the next function.
//go:noinline

func helper() {}

// -----------------------------------------------------------------------------
// Unexported functions

// --- Methods ---
// Keep this doc comment above the declaration.
func create() { _ = `
// --- Interfaces ---

// -----------------------------------------------------------------------------
// Interfaces

` }
]],
  },
  {
    name = "entry point heading preserves documentation and groups helpers separately",
    input = [[package main

const limit = 1

// main starts the program.
func main() { run() }

func run() {}
]],
    expected = [[package main

// -----------------------------------------------------------------------------
// Constants

const limit = 1

// -----------------------------------------------------------------------------
// Entry point

// main starts the program.
func main() { run() }

// -----------------------------------------------------------------------------
// Unexported functions

func run() {}
]],
  },
  {
    name = "handwritten entry point heading prevents duplicates",
    input = [[package main

// Entry point

func main() {}
]],
  },
  {
    name = "ordinary main functions and methods retain their labels",
    input = [[package p

func main() {}

func (s service) main() {}
]],
    expected = [[package p

// -----------------------------------------------------------------------------
// Unexported functions

func main() {}

// -----------------------------------------------------------------------------
// Unexported methods

func (s service) main() {}
]],
  },
  {
    name = "migrate generated Private headings and respect handwritten labels",
    input = [[package p

// --- Private functions ---

func helper() {}

// -----------------------------------------------------------------------------
// Private methods

func (s service) setup() {}

// Private functions

func cleanup() {}
]],
    expected = [[package p

// -----------------------------------------------------------------------------
// Unexported functions

func helper() {}

// -----------------------------------------------------------------------------
// Unexported methods

func (s service) setup() {}

// Private functions

func cleanup() {}
]],
  },
}

for _, case in ipairs(cases) do
  local result, err = sections.add(lines(case.input))
  assert(result, err)
  assert(table.concat(result, "\n") == (case.expected or case.input), case.name .. ": " .. vim.inspect(result))
  assert(vim.deep_equal(sections.add(result), result), case.name .. ": not idempotent")
end

for _, case in ipairs({
  { "package p\nfunc Broken( {}", "syntax errors" },
  { "package p\n//line generated.go:10\nfunc Work() {}", "line directives" },
  { "func Work() {}", "package declaration" },
}) do
  local result, err = sections.add(lines(case[1]))
  assert(not result and err and err:find(case[2], 1, true), tostring(err))
end

local original_buf = vim.api.nvim_get_current_buf()
local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(buf)
vim.bo[buf].filetype = "go"
vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines(cases[1].input))
vim.cmd("let &l:undolevels = &l:undolevels")
dofile("lua/config/autocmds.lua")
vim.cmd.GoSectionComments()
assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), lines(cases[1].expected)))
local changedtick = vim.api.nvim_buf_get_changedtick(buf)
vim.cmd.GoSectionComments()
assert(vim.api.nvim_buf_get_changedtick(buf) == changedtick, "rerunning the command edited the buffer")
vim.cmd("silent undo")
assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), lines(cases[1].input)), "one undo failed")
vim.api.nvim_set_current_buf(original_buf)
vim.api.nvim_buf_delete(buf, { force = true })

print("Passed Go section comment fixtures, command idempotence, and single undo")
