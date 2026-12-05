return {
  {
    "folke/snacks.nvim",
    opts = {
      lazygit = {
        -- Keep LazyGit colorful when Neovim inherits NO_COLOR.
        env = { NO_COLOR = "" },
      },
    },
  },
}
