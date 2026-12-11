local M = {}

local function report(message, level)
  vim.notify(message, level or vim.log.levels.ERROR, { title = "GoWrapLines" })
end

function M.apply(buf)
  if vim.bo[buf].filetype ~= "go" or not vim.bo[buf].modifiable then
    report("GoWrapLines requires a modifiable Go buffer.", vim.log.levels.WARN)
    return
  end

  local formatter = require("config.golangci_lint").executable()
  if formatter == "" then
    report("golangci-lint was not found. Restore the pinned tools and try again.")
    return
  end
  local config = vim.api.nvim_get_runtime_file("scripts/golines.yml", false)[1]
  if not config then
    report("Could not find scripts/golines.yml in the Neovim configuration.")
    return
  end

  local changedtick = vim.api.nvim_buf_get_changedtick(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local source = table.concat(lines, "\n") .. "\n"
  local ok, result = pcall(function()
    return vim.system({ formatter, "fmt", "--stdin", "--config", config }, { stdin = source, text = true }):wait(3000)
  end)
  if not ok then
    report(tostring(result))
    return
  end

  -- golangci-lint can report formatting errors on stderr with exit code zero.
  local stderr = vim.trim(result.stderr or "")
  if stderr ~= "" then
    report(stderr)
    return
  end
  if result.code ~= 0 then
    report(
      result.code == 124 and "golangci-lint timed out." or ("golangci-lint exited with code %d."):format(result.code)
    )
    return
  end

  local output = result.stdout or ""
  if output == source then
    return
  end
  if vim.trim(output) == "" then
    report("golangci-lint returned empty output.")
    return
  end
  if
    not vim.api.nvim_buf_is_loaded(buf)
    or not vim.bo[buf].modifiable
    or vim.api.nvim_buf_get_changedtick(buf) ~= changedtick
  then
    report("The buffer changed during formatting. Run GoWrapLines again.", vim.log.levels.WARN)
    return
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(output:gsub("\n$", ""), "\n", { plain = true }))
end

return M
