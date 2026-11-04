return {
  {
    "hat0uma/csvview.nvim",
    cmd = { "CsvViewEnable", "CsvViewDisable", "CsvViewToggle", "CsvViewInfo" },
    keys = {
      { "<leader>vv", "<cmd>CsvViewToggle<cr>", desc = "Toggle CSV view" },
      { "<leader>vi", "<cmd>CsvViewInfo<cr>", desc = "CSV view info" },
    },
    ---@module "csvview"
    ---@type CsvView.Options
    opts = {
      parser = {
        comments = { "#", "//" },
      },
      keymaps = {
        textobject_field_inner = { "if", mode = { "o", "x" } },
        textobject_field_outer = { "af", mode = { "o", "x" } },
        jump_next_field_end = { "<Tab>", mode = { "n", "v" } },
        jump_prev_field_end = { "<S-Tab>", mode = { "n", "v" } },
        jump_next_row = { "<Enter>", mode = { "n", "v" } },
        jump_prev_row = { "<S-Enter>", mode = { "n", "v" } },
      },
    },
  },
}
