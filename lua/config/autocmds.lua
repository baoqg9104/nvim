-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

vim.api.nvim_create_user_command("GoSectionComments", function()
  require("config.go_section_comments").apply(vim.api.nvim_get_current_buf())
end, { desc = "Add or refresh Go section comments" })

local function create_gofumpt_command(name, formatter, description)
  vim.api.nvim_create_user_command(name, function()
    local buf = vim.api.nvim_get_current_buf()
    if vim.bo[buf].filetype ~= "go" or not vim.bo[buf].modifiable then
      vim.notify(name .. " requires a modifiable Go buffer.", vim.log.levels.WARN)
      return
    end

    require("conform").format({
      bufnr = buf,
      formatters = { formatter },
      lsp_format = "never",
      timeout_ms = 3000,
      async = false,
      quiet = true,
    }, function(err)
      if err then
        vim.notify("gofumpt failed. " .. err, vim.log.levels.ERROR, { title = name })
      end
    end)
  end, { desc = description })
end

create_gofumpt_command("GoGroupParams", "gofumpt_group_params", "Format Go and group parameters of the same type")
create_gofumpt_command("GoBalanceCalls", "gofumpt_balance_calls", "Format Go and balance multiline call parentheses")
create_gofumpt_command("GoExplicitReturns", "gofumpt_explicit_returns", "Spell out named Go return values")

vim.api.nvim_create_user_command("GoAlignTags", function()
  require("config.go_style").run("tagalign", "GoAlignTags", true)
end, { desc = "Align and sort Go struct tags" })

vim.api.nvim_create_user_command("GoCheckDocComments", function()
  require("config.go_style").run("godot", "GoCheckDocComments")
end, { desc = "List Go declaration comments missing final periods" })

vim.api.nvim_create_user_command("GoFixDocComments", function()
  require("config.go_style").run("godot", "GoFixDocComments", true)
end, { desc = "Add missing final periods to Go declaration comments" })

vim.api.nvim_create_user_command("GoWrapLines", function()
  require("config.go_wrap_lines").apply(vim.api.nvim_get_current_buf())
end, { desc = "Wrap long Go lines at a target of 120 columns" })

vim.api.nvim_create_user_command("XlsxToCsv", function(opts)
  if #opts.fargs > 2 then
    vim.notify("Usage: XlsxToCsv {workbook.xlsx} [sheet] (escape spaces with a backslash)", vim.log.levels.ERROR)
    return
  end
  require("config.xlsx_to_csv").convert(opts.fargs[1], opts.fargs[2])
end, { nargs = "+", complete = "file", desc = "Convert an Excel worksheet to CSV and open it" })
