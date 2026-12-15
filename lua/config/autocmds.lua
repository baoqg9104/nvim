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

vim.api.nvim_create_user_command("GoLintConfig", function()
  require("config.golangci_lint").open_config()
end, { desc = "Open or create the project's GolangCI-Lint config" })

vim.api.nvim_create_user_command("XlsxToCsv", function(opts)
  if #opts.fargs > 2 then
    vim.notify("Usage: XlsxToCsv {workbook.xlsx} [sheet] (escape spaces with a backslash)", vim.log.levels.ERROR)
    return
  end
  require("config.xlsx_to_csv").convert(opts.fargs[1], opts.fargs[2])
end, { nargs = "+", complete = "file", desc = "Convert an Excel worksheet to CSV and open it" })

vim.api.nvim_create_user_command("MasonPin", function(opts)
  require("config.mason_pin").pin(opts.fargs)
end, {
  nargs = "*",
  complete = function(prefix)
    return require("config.mason_pin").complete(prefix)
  end,
  desc = "Pin installed Mason versions in tools-lock.json",
})
