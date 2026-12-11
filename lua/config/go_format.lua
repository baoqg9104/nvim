local M = {}

M.stages = {
  "sort_go_interface_methods",
  "sort_go_implementations",
  "normalize_go_import_groups",
  "goimports",
  "gofumpt",
}

-- A single Conform formatter keeps the transaction atomic. Conform's normal
-- formatter list skips unavailable stages and continues after execution errors.
function M.format(self, ctx, lines, callback)
  local conform = require("conform")
  -- Conform can apply only one side of a declaration move when filtering a range diff.
  local stages = ctx.range and vim.list_slice(M.stages, 3) or M.stages
  local stage = "go_pipeline"
  local started = vim.uv.hrtime()
  local function remaining()
    return self.timeout_ms - (vim.uv.hrtime() - started) / 1e6
  end
  local ok, output = pcall(function()
    for _, name in ipairs(stages) do
      stage = name
      local info = conform.get_formatter_info(name, ctx.buf)
      assert(info.available, info.available_msg or "formatter unavailable")
    end

    -- Check dependencies before any transformation, even if a helper would
    -- otherwise skip incomplete source before reaching its query.
    stage = stages[1]
    local parser = vim.treesitter.get_string_parser("package p\n", "go")
    local trees = parser:parse()
    assert(trees and trees[1], "Go parser returned no syntax tree")
    stage = "normalize_go_import_groups"
    vim.treesitter.query.parse("go", "(comment) @comment")

    local current = lines
    for _, name in ipairs(stages) do
      stage = name
      local budget = remaining()
      assert(budget > 0, "formatting timed out")
      -- Recheck just before execution: format_lines silently skips unavailable
      -- formatters, including a tool removed after the initial preflight.
      local info = conform.get_formatter_info(name, ctx.buf)
      assert(info.available, info.available_msg or "formatter unavailable")
      local err, result = conform.format_lines({ name }, current, {
        bufnr = ctx.buf,
        timeout_ms = math.max(1, math.floor(budget)),
        async = false,
        quiet = true,
      })
      assert(not err, err and err.message)
      assert(result, "formatter returned no output")
      assert(remaining() > 0, "formatting timed out")
      current = result
    end
    return current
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
