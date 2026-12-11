local M = {}

local snapshot = "buffer.go"

local function lint(source, linter)
  local binary = require("config.golangci_lint").executable()
  assert(binary ~= "", "golangci-lint was not found. Restore the pinned tools and try again.")

  local directory = vim.fn.tempname()
  assert(vim.fn.mkdir(directory, "", 448) == 1, "Could not create a temporary Go workspace.")
  local ok, result = pcall(function()
    assert(
      vim.fn.writefile({ "module example.invalid/neovim-go-style", "", "go 1.20" }, directory .. "/go.mod") == 0,
      "Could not initialize the temporary Go module."
    )
    assert(
      vim.fn.writefile(vim.split(source, "\n", { plain = true }), directory .. "/" .. snapshot, "b") == 0,
      "Could not write the Go buffer snapshot."
    )
    return vim
      .system({
        binary,
        "run",
        "--no-config",
        "--enable-only=" .. linter,
        "--allow-parallel-runners",
        "--output.json.path=stdout",
        "--output.text.path=",
        "--show-stats=false",
        "--max-issues-per-linter=0",
        "--max-same-issues=0",
        "--uniq-by-line=false",
        snapshot,
      }, {
        cwd = directory,
        text = true,
        env = {
          GO111MODULE = "on",
          GOFLAGS = "",
          GOPROXY = "off",
          GOSUMDB = "off",
          GOTOOLCHAIN = "local",
          GOWORK = "off",
        },
      })
      :wait(15000)
  end)
  vim.fn.delete(directory, "rf")
  assert(ok, result)

  assert(result.code ~= 124, "golangci-lint timed out.")
  local stderr = vim.trim(result.stderr or "")
  assert(stderr == "", stderr)
  assert(result.code == 0 or result.code == 1, ("golangci-lint exited with code %d."):format(result.code))
  local payload = vim.json.decode(result.stdout or "")
  local issues = payload.Issues
  if issues == nil or issues == vim.NIL then
    issues = {}
  end
  assert(
    type(issues) == "table" and (result.code == 0 or #issues > 0),
    "golangci-lint returned no findings or error details."
  )
  for _, issue in ipairs(issues) do
    assert(issue.FromLinter == linter, issue.Text or "golangci-lint could not check the buffer.")
    assert(
      vim.fs.basename(issue.Pos.Filename) == snapshot,
      "golangci-lint returned an issue outside the buffer snapshot."
    )
  end
  return issues
end

local function is_tag(text)
  local quote = text:sub(1, 1)
  return #text >= 2 and (quote == "`" or quote == '"') and text:sub(-1) == quote and not text:find("\n", 1, true)
end

local function is_tag_edit(before, after)
  return is_tag(before) and is_tag(after)
end

local function adds_period(before, after)
  if #after ~= #before + 1 then
    return false
  end
  local index = 1
  while index <= #before and before:byte(index) == after:byte(index) do
    index = index + 1
  end
  return after:sub(index, index) == "." and before:sub(index) == after:sub(index + 1)
end

local function apply_fixes(source, issues, linter)
  local validate = linter == "tagalign" and is_tag_edit or adds_period
  local edits = {}
  for _, issue in ipairs(issues) do
    local fix = assert(issue.SuggestedFixes and issue.SuggestedFixes[1], linter .. " returned a finding without a fix.")
    for _, edit in ipairs(fix.TextEdits) do
      local first, last = edit.Pos, edit.End
      assert(first >= 0 and first <= last and last <= #source, linter .. " returned an invalid edit range.")
      local replacement = vim.base64.decode(edit.NewText)
      assert(
        validate(source:sub(first + 1, last), replacement),
        linter .. " returned a fix that did not match the requested edit."
      )
      edits[#edits + 1] = { first = first, last = last, replacement = replacement }
    end
  end

  table.sort(edits, function(a, b)
    return a.first > b.first
  end)
  local output, boundary = source, #source
  for _, edit in ipairs(edits) do
    assert(edit.last <= boundary, linter .. " returned overlapping edits.")
    output = output:sub(1, edit.first) .. edit.replacement .. output:sub(edit.last + 1)
    boundary = edit.first
  end
  return output
end

local function check(win, buf, issues)
  assert(vim.api.nvim_win_is_valid(win), "The original window was closed.")
  local items = vim.tbl_map(function(issue)
    return { bufnr = buf, lnum = issue.Pos.Line, col = issue.Pos.Column, text = issue.Text, type = "W" }
  end, issues)
  assert(
    vim.fn.setloclist(win, {}, "r", { title = "Go doc comments", items = items }) == 0,
    "Could not update the location list."
  )
  if #items > 0 then
    vim.api.nvim_win_call(win, function()
      vim.cmd.lopen()
    end)
  else
    vim.notify("No Go doc-comment punctuation issues found.")
  end
end

function M.run(linter, title, edit)
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].filetype ~= "go" or (edit and not vim.bo[buf].modifiable) then
    local requirement = edit and "a modifiable Go buffer." or "a Go buffer."
    vim.notify(title .. " requires " .. requirement, vim.log.levels.WARN)
    return
  end

  local win = vim.api.nvim_get_current_win()
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local source = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
  local ok, err = pcall(function()
    local issues = lint(source, linter)
    assert(
      vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_changedtick(buf) == tick,
      "The buffer changed during the check. Run the command again."
    )
    if edit then
      local output = apply_fixes(source, issues, linter)
      if output ~= source then
        assert(vim.bo[buf].modifiable, "The Go buffer is no longer modifiable.")
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(output:sub(1, -2), "\n", { plain = true }))
      end
    else
      check(win, buf, issues)
    end
  end)
  if not ok then
    vim.notify(tostring(err), vim.log.levels.ERROR, { title = title })
  end
end

return M
