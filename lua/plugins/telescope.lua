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
        lsp_references = {
          file_ignore_patterns = { "_test%.go$" },
        },
        lsp_implementations = {
          file_ignore_patterns = { "_test%.go$" },
        },
      },
    },
  },
}
