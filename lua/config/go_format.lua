local M = {}

-- Apply both custom sorting and project formatting as one Conform edit.
function M.format(self, ctx, lines, callback)
  local started = vim.uv.hrtime()
  local stage = "declaration sorting"
  local ok, output = pcall(function()
    local current = lines
    -- Sorting can move declarations outside the selected range.
    if not ctx.range then
      current = require("config.go_interface_sort").sort(current)
      current = require("config.go_implementation_sort").sort(current)
    end

    stage = "golangci-lint"
    local golangci = require("config.golangci_lint")
    local config = golangci.project(ctx.dirname)
    local source = table.concat(current, "\n") .. "\n"
    if not config or not source:find("%S") then
      return current
    end

    local binary = golangci.executable()
    assert(binary ~= "", "golangci-lint was not found. Restore the pinned tools and try again.")
    local remaining = self.timeout_ms - math.ceil((vim.uv.hrtime() - started) / 1e6)
    assert(remaining > 0, "formatting timed out")
    local result = vim
      .system({ binary, "fmt", "--stdin", "--config", config }, { cwd = ctx.dirname, stdin = source, text = true })
      :wait(remaining)
    local stderr = vim.trim(result.stderr or "")
    assert(result.code ~= 124, "formatting timed out")
    assert(stderr == "", stderr)
    assert(result.code == 0, "golangci-lint exited with code " .. result.code)
    assert(result.stdout and result.stdout:find("%S"), "golangci-lint returned empty output")
    return vim.split(result.stdout:gsub("\n$", ""), "\n", { plain = true })
  end)

  if not ok then
    local message = ("Go formatting failed [%s]: %s"):format(stage, tostring(output))
    vim.notify(message, vim.log.levels.ERROR, { title = "Go formatting" })
    callback(message)
    return
  end
  callback(nil, output)
end

return M
