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
              yank_relative_path = function(picker)
                if vim.fn.mode():find("^[vV]") then
                  picker.list:select()
                end
                local paths = {}
                for _, item in ipairs(picker:selected({ fallback = true })) do
                  local path = Snacks.picker.util.path(item)
                  if path then
                    paths[#paths + 1] = vim.fs.relpath(picker:cwd(), path)
                  end
                end
                picker.list:set_selected()
                vim.fn.setreg(vim.v.register, table.concat(paths, "\n"), "l")
                Snacks.notify.info("Yanked " .. #paths .. " relative paths")
              end,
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
                keys = {
                  ["H"] = "toggle_hidden_and_tests",
                  ["Y"] = { "yank_relative_path", mode = { "n", "x" } },
                },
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
