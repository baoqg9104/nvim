return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        harper_ls = {
          filetypes = { "markdown", "text", "gitcommit", "go", "lua", "python" },
          get_language_id = function(_, filetype)
            return filetype == "text" and "plaintext" or filetype
          end,
          settings = {
            ["harper-ls"] = {
              dialect = "American",
              linters = {
                SpellCheck = true,
                AnA = true,
                SentenceCapitalization = true,
                UnclosedQuotes = true,
                WrongApostrophe = true,
                RepeatedWords = true,
                Spaces = true,
                LongSentences = false,
                SpelledNumbers = false,
              },
              codeActions = { ForceStable = true },
            },
          },
        },
      },
    },
  },
}
