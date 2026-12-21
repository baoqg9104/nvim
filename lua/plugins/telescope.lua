-- Telescope drops ignored LSP locations before opening the picker.
-- Filter at display time so the same results can be shown again.
local function attach_test_toggle(prompt_bufnr, map)
  local picker = require("telescope.actions.state").get_current_picker(prompt_bufnr)
  local original = picker.file_ignore_patterns or {}
  local hidden = vim.list_extend(vim.deepcopy(original), { "_test%.go$" })
  picker.file_ignore_patterns = hidden

  local function toggle()
    picker.file_ignore_patterns = picker.file_ignore_patterns == hidden and original or hidden
    picker:refresh()
  end

  for _, mode in ipairs({ "i", "n" }) do
    map(mode, "<M-h>", toggle, { desc = "Toggle Go test files" })
  end
  return true
end

return {
  {
    "nvim-telescope/telescope.nvim",
    opts = {
      pickers = {
        find_files = {
          file_ignore_patterns = { "_test%.go$" },
        },
        git_files = {
          file_ignore_patterns = { "_test%.go$" },
        },
        live_grep = {
          file_ignore_patterns = { "_test%.go$" },
        },
        lsp_references = { jump_type = "never", attach_mappings = attach_test_toggle },
        lsp_implementations = { jump_type = "never", attach_mappings = attach_test_toggle },
      },
    },
  },
}
