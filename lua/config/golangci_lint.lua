local M = {}

function M.executable()
  local mason = vim.fn.stdpath("data") .. "/mason/bin/golangci-lint"
  return vim.fn.executable(mason) == 1 and mason or vim.fn.exepath("golangci-lint")
end

return M
