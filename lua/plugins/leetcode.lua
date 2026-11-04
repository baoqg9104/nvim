local leet_arg = "leetcode.nvim"

return {
  "kawre/leetcode.nvim",
  cmd = "Leet",
  lazy = vim.fn.argv(0, -1) ~= leet_arg,
  dependencies = {
    "nvim-telescope/telescope.nvim",
    "nvim-lua/plenary.nvim",
    "MunifTanjim/nui.nvim",
  },
  opts = {
    arg = leet_arg,
    lang = "python3",
    picker = { provider = "telescope" },
    plugins = { non_standalone = true },
  },
}
