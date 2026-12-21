local function new_draft()
  local dir = vim.fs.joinpath(vim.fn.stdpath("data"), "drafts")
  vim.fn.mkdir(dir, "p", 448) -- 0700

  -- Give Harper a Markdown URI before the first write.
  local name = ("note-%s-%d-%d.md"):format(os.date("%Y%m%d-%H%M%S"), vim.fn.getpid(), vim.uv.hrtime())
  vim.cmd.edit(vim.fn.fnameescape(vim.fs.joinpath(dir, name)))
  if vim.bo.filetype ~= "markdown" then
    vim.bo.filetype = "markdown"
  end
  vim.cmd.startinsert()
end

return {
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      for _, item in ipairs(opts.dashboard.preset.keys) do
        if item.key == "n" then
          item.action = new_draft
          break
        end
      end
    end,
  },
}
