-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

-- Spell is window-local. A split can inherit an already suppressed value.
local harper_group = vim.api.nvim_create_augroup("harper_spelling", { clear = true })
local function sync_spelling(win, leaving)
  local buf = vim.api.nvim_win_get_buf(win)
  local saved = vim.w[win].harper_spell
  if saved and (leaving or saved.buf ~= buf or not vim.lsp.get_clients({ bufnr = buf, name = "harper_ls" })[1]) then
    if saved.buf == buf then
      vim.wo[win][0].spell = saved.spell
    end
    vim.w[win].harper_spell = nil
  elseif not saved and not leaving and vim.lsp.get_clients({ bufnr = buf, name = "harper_ls" })[1] then
    local spell = vim.wo[win].spell
    for _, other in ipairs(vim.fn.win_findbuf(buf)) do
      local source = vim.w[other].harper_spell
      if source and source.buf == buf then
        spell = source.spell
        break
      end
    end
    vim.w[win].harper_spell = { buf = buf, spell = spell }
    vim.wo[win][0].spell = false
  end
end

vim.api.nvim_create_autocmd({ "BufWinEnter", "BufWinLeave", "WinEnter" }, {
  group = harper_group,
  callback = function(event)
    sync_spelling(vim.api.nvim_get_current_win(), event.event == "BufWinLeave")
  end,
})

vim.api.nvim_create_autocmd({ "LspAttach", "LspDetach", "WinNew" }, {
  group = harper_group,
  callback = function()
    vim.schedule(function()
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        sync_spelling(win)
      end
    end)
  end,
})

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
