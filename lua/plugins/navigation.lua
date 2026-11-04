return {
  {
    "folke/snacks.nvim",
    opts = {
      picker = {
        sources = {
          explorer = {
            hidden = false,
            exclude = { "**/*_test.go" },
            actions = {
              toggle_hidden_and_tests = function(picker)
                picker.opts.hidden = not picker.opts.hidden
                picker.opts.exclude = picker.opts.hidden and {} or { "**/*_test.go" }
                picker.list:set_target()
                picker:find()
              end,
            },
            win = {
              list = {
                wo = {
                  number = true,
                  relativenumber = true,
                },
                keys = { ["H"] = "toggle_hidden_and_tests" },
              },
              input = {
                keys = { ["<a-h>"] = { "toggle_hidden_and_tests", mode = { "i", "n" } } },
              },
            },
          },
        },
      },
    },
  },
}
