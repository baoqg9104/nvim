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
    "sort_go_implementations",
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

local function format(source, filename, range)
  notifications = {}
  vim.api.nvim_buf_set_name(buf, filename or root .. "/module/sub/input.go")
  local input = vim.split(source, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, input)
  local calls, failure = 0, nil
  conform.format({ bufnr = buf, range = range }, function(err)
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
  expect_failure("normalize_go_import_groups", "query unavailable")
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
    .. 'type store int\nfunc (s store) Delete() { fmt.Println(strings.TrimSpace(" x ")) }\n'
    .. "func helper() {}\nfunc (s *store) Add() {}\nfunc DeleteRecord() {}\nfunc AddRecord() {}"
  local basic_err, formatted = format(basic)
  assert(not basic_err, basic_err)
  local tree = vim.treesitter.get_string_parser(formatted .. "\n", "go"):parse()[1]
  assert(not tree:root():has_error(), "pipeline emitted invalid Go")
  assert(not formatted:find('"fmt"\n\n\t"strings"', 1, true), "import groups were not normalized")
  assert(formatted:find("func (s *store) Add", 1, true) < formatted:find("func (s store) Delete", 1, true))
  assert(formatted:find("func AddRecord", 1, true) < formatted:find("func DeleteRecord", 1, true))
  assert(formatted:find("func (s store) Delete", 1, true) < formatted:find("func helper", 1, true))
  local repeat_err, repeated = format(formatted)
  assert(not repeat_err and repeated == formatted, "full formatter pipeline is not idempotent")

  local selection = [[package p

func Delete()   {}

func Update() {}

func Get() {}

func Add() {}]]
  local range_err, selected = format(selection, nil, { start = { 3, 0 }, ["end"] = { 3, 18 } })
  assert(not range_err, range_err)
  assert(selected == selection:gsub("%)   {", ") {"), "range formatting changed declaration order or skipped spacing")

  local plain_sections = "package p\n\ntype first int\n\ntype second int\n\nfunc helper() {}\n\nfunc New() {}"
  local plain_err, plain = format(plain_sections, root .. "/module/sub/section_save.go")
  assert(not plain_err and not plain:find("// ---", 1, true), "ordinary formatting inserted section headings")
  local headings_hook = vim.api.nvim_create_autocmd("BufWritePre", {
    buffer = buf,
    callback = function()
      conform.format({ bufnr = buf }, function(err)
        assert(not err, err)
      end)
    end,
  })
  vim.cmd("silent write")
  vim.api.nvim_del_autocmd(headings_hook)
  local saved_lines = vim.fn.readfile(vim.api.nvim_buf_get_name(buf))
  assert(table.concat(saved_lines, "\n") == plain, "format-on-save inserted section headings")

  local sections = require("config.go_section_comments")
  local with_headings = assert(sections.add(vim.split(plain_sections, "\n", { plain = true })))
  assert(vim.tbl_contains(with_headings, "// Types"), "missing Types heading")
  local headings_err, headed = format(table.concat(with_headings, "\n"))
  assert(not headings_err, headings_err)
  assert(
    vim.deep_equal(vim.split(headed, "\n", { plain = true }), with_headings),
    "formatting crossed section headings"
  )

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

  dofile("lua/config/autocmds.lua")
  local signature = "func lookup(studentID string, recordID string, archived bool, note string) {}"
  local grouped_signature = "func lookup(studentID, recordID string, archived bool, note string) {}"
  local params = "package p\n\n" .. signature
  local params_file = root .. "/module/sub/nested/params.go"
  local params_err, ordinary = format(params, params_file)
  assert(not params_err and ordinary == params, "ordinary Go formatting grouped the parameters")
  vim.cmd.GoGroupParams()
  local grouped = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  assert(table.concat(grouped, "\n") == "package p\n\n" .. grouped_signature, "command grouped parameters incorrectly")
  local changedtick = vim.api.nvim_buf_get_changedtick(buf)
  vim.cmd.GoGroupParams()
  assert(vim.api.nvim_buf_get_changedtick(buf) == changedtick, "grouping the same buffer again changed it")

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package p", "//gofumpt:diagnose" })
  vim.cmd.GoGroupParams()
  local diagnose = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  assert(diagnose:find("-lang=go1.21", 1, true) and diagnose:find("-modpath=example.com/nested", 1, true))

  local invalid = { "package p", "func broken(" }
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, invalid)
  notifications = {}
  vim.cmd.GoGroupParams()
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), invalid), "failed command applied edits")
  assert(#notifications == 1 and notifications[1].level == vim.log.levels.ERROR, "missing command error notification")

  local inline_close = "\t\tctx, record)"
  local separate_close = "\t\tctx, record,\n\t)"
  local call_fixture = table.concat({
    "package p",
    "",
    "func run(ctx string, record string) {",
    "\tsave(",
    inline_close,
    "}",
    "",
    "func save(ctx string, record string) {}",
  }, "\n")
  local balance_err, unbalanced = format(call_fixture, root .. "/module/sub/calls.go")
  assert(not balance_err and unbalanced == call_fixture, "ordinary Go formatting balanced the call")
  vim.cmd.GoBalanceCalls()
  local balanced = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  local expected = call_fixture:gsub(vim.pesc(inline_close), separate_close)
  assert(balanced == expected, "command did not balance the call independently of parameter grouping")
  local balanced_tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.cmd.GoBalanceCalls()
  assert(vim.api.nvim_buf_get_changedtick(buf) == balanced_tick, "balancing the same buffer again changed it")

  local tagged_field = 'Name string `json:"name"  db:"name"`'
  local long_comment = "// " .. string.rep("Keep the exact words of this comment. ", 4) .. "End."
  local short_call =
    "update(config.PrimaryAddress, config.SecondaryAddress, config.LookupTimeout, config.MaximumAttempts)"
  local long_call =
    "client := NewClient(config.APIBaseURL, config.AuthenticationToken, config.RequestTimeout, config.MaxRetries, config.UserAgent)"
  local wrap_fixture = table.concat({
    "package p",
    "",
    "type record struct {",
    "\t" .. tagged_field,
    "}",
    "",
    long_comment,
    "func connect(config Config) {",
    "\t" .. short_call,
    "\t" .. long_call,
    "\t_ = client",
    "}",
  }, "\n")
  local wrap_file = root .. "/module/sub/wrap.go"
  local wrap_err, unwrapped = format(wrap_fixture, wrap_file)
  assert(not wrap_err, wrap_err)
  assert(unwrapped:find(long_call, 1, true), "the normal Go pipeline wrapped the long call")
  vim.cmd("let &l:undolevels = &l:undolevels")
  notifications = {}
  vim.cmd.GoWrapLines()
  assert(#notifications == 0, vim.inspect(notifications))
  local wrapped = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  assert(wrapped:find("client := NewClient(\n\t\tconfig.APIBaseURL,\n", 1, true), "long call was not wrapped")
  assert(wrapped:find(short_call, 1, true), "call within the 120-column target was wrapped")
  assert(wrapped:find(long_comment, 1, true), "long comment changed")
  assert(wrapped:find(tagged_field, 1, true), "struct tags changed")
  assert(vim.fn.filereadable(wrap_file) == 0, "wrapping wrote to disk")
  local wrapped_tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.cmd.GoWrapLines()
  assert(vim.api.nvim_buf_get_changedtick(buf) == wrapped_tick, "wrapping the same buffer again changed it")
  vim.cmd("silent undo")
  assert(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") == unwrapped, "one undo failed")

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, invalid)
  notifications = {}
  vim.cmd.GoWrapLines()
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), invalid), "failed wrap command applied edits")
  assert(#notifications == 1 and notifications[1].level == vim.log.levels.ERROR, "missing wrap error notification")
  assert(notifications[1].message:find("expected", 1, true), "formatter syntax error was not reported")

  local returns = "package p\n\nfunc defaults() (page, size int) {\n\tpage, size = 1, 20\n\treturn\n}"
  local returns_err, ordinary_returns = format(returns, root .. "/module/sub/returns.go")
  assert(not returns_err and ordinary_returns == returns, "ordinary Go formatting rewrote a bare return")
  vim.cmd.GoExplicitReturns()
  local explicit = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  assert(explicit == returns:gsub("\treturn\n", "\treturn page, size\n"), "named returns were not spelled out")
  local explicit_tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.cmd.GoExplicitReturns()
  assert(vim.api.nvim_buf_get_changedtick(buf) == explicit_tick, "explicit returns were not idempotent")

  local style_source = [[package p

// -----------------------------------------------------------------------------
// Types

// É describes a user
type É struct {
	Name string `validate:"required" json:"name"`
	Email string `json:"email_address" validate:"required,email"`
}]]
  local style_file = root .. "/module/sub/style.go"
  local style_err, original_style = format(style_source, style_file)
  assert(not style_err, style_err)
  local old_tag = '`validate:"required" json:"name"`'
  assert(original_style:find(old_tag, 1, true), "ordinary Go formatting reordered tags")
  assert(original_style:find("// É describes a user\n", 1, true), "ordinary Go formatting punctuated the comment")
  vim.cmd("let &l:undolevels = &l:undolevels")
  notifications = {}
  vim.cmd.GoAlignTags()
  assert(#notifications == 0, vim.inspect(notifications))
  local aligned = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  local new_tag = '`json:"name"          validate:"required"`'
  assert(aligned == original_style:gsub(vim.pesc(old_tag), new_tag), "tagalign changed text outside the expected tag")
  local aligned_tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.cmd.GoAlignTags()
  assert(vim.api.nvim_buf_get_changedtick(buf) == aligned_tick, "tag alignment was not idempotent")
  vim.cmd("silent undo")
  assert(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") == original_style, "one tag undo failed")

  local doc_tick = vim.api.nvim_buf_get_changedtick(buf)
  local win = vim.api.nvim_get_current_win()
  vim.cmd.GoCheckDocComments()
  local findings = vim.fn.getloclist(win)
  assert(#findings == 1 and findings[1].bufnr == buf and findings[1].lnum == 6, vim.inspect(findings))
  assert(findings[1].text:find("period", 1, true), "missing punctuation finding")
  vim.api.nvim_set_current_win(win)
  vim.cmd.GoCheckDocComments()
  assert(vim.deep_equal(vim.fn.getloclist(win), findings), "repeat comment check changed the findings")
  assert(vim.api.nvim_buf_get_changedtick(buf) == doc_tick, "doc-comment check edited the buffer")
  assert(vim.fn.filereadable(style_file) == 0, "style command saved the Go buffer")
  vim.api.nvim_win_call(win, function()
    vim.cmd.lclose()
  end)

  local after_block = "/* Count is the number of users */"
  local multiline_end = "// and ends with spaces  "
  local unfixed = table.concat({
    original_style,
    "",
    after_block,
    "var Count int",
    "",
    "// Total has two lines",
    multiline_end,
    "var Total int",
  }, "\n")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(unfixed, "\n", { plain = true }))
  vim.cmd("let &l:undolevels = &l:undolevels")
  notifications = {}
  vim.cmd.GoFixDocComments()
  assert(#notifications == 0, vim.inspect(notifications))
  local fixed = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  local fixed_expected = unfixed
    :gsub("// É describes a user\n", "// É describes a user.\n")
    :gsub(vim.pesc(after_block), "/* Count is the number of users. */")
    :gsub(vim.pesc(multiline_end), "// and ends with spaces.  ")
  assert(fixed == fixed_expected, "doc-comment fix changed more than punctuation or skipped a period")
  local fixed_tick = vim.api.nvim_buf_get_changedtick(buf)
  vim.cmd.GoFixDocComments()
  assert(vim.api.nvim_buf_get_changedtick(buf) == fixed_tick, "doc-comment fixes were not idempotent")
  vim.cmd("silent undo")
  assert(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") == unfixed, "one comment undo failed")

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, invalid)
  notifications = {}
  vim.cmd.GoAlignTags()
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), invalid), "failed tag alignment applied edits")
  assert(#notifications == 1 and notifications[1].level == vim.log.levels.ERROR, "missing tag alignment error")

  notifications = {}
  vim.cmd.GoFixDocComments()
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), invalid), "failed comment fix applied edits")
  assert(#notifications == 1 and notifications[1].level == vim.log.levels.ERROR, "missing doc-comment fix error")

  vim.bo[buf].filetype = "text"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(params, "\n", { plain = true }))
  notifications = {}
  vim.cmd.GoGroupParams()
  assert(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") == params, "command edited a non-Go buffer")
  assert(#notifications == 1 and notifications[1].level == vim.log.levels.WARN, "missing non-Go buffer warning")
end, debug.traceback)

vim.notify = original_notify
require("conform.lsp_format").format = original_lsp
vim.lsp.get_clients = original_clients
vim.api.nvim_buf_delete(buf, { force = true })
vim.fn.delete(root, "rf")
assert(ok, failure)
print("Passed Go pipeline and on-demand formatting command integration regressions")
