local function module_path(ctx)
  local go_mod = vim.fs.find("go.mod", { path = ctx.dirname, upward = true })[1]
  if go_mod then
    for _, line in ipairs(vim.fn.readfile(go_mod)) do
      local module = line:match("^%s*module%s+([^%s]+)")
      if module then
        return (module:gsub('^"', ""):gsub('"$', ""))
      end
    end
  end
end

return {
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        go = { "sort_go_interface_methods", "normalize_go_import_groups", "goimports", "gofumpt" },
      },
      formatters = {
        sort_go_interface_methods = {
          format = function(_, _, lines, callback)
            callback(nil, require("config.go_interface_sort").sort(lines))
          end,
        },
        normalize_go_import_groups = {
          -- goimports preserves existing blank-line groups. Remove those first
          -- so -local can rebuild the groups in the requested order.
          format = function(_, _, lines, callback)
            callback(nil, require("config.go_import_groups").normalize(lines))
          end,
        },
        goimports = {
          prepend_args = function(_, ctx)
            local module = module_path(ctx)
            return module and { "-local", module } or {}
          end,
        },
        gofumpt = {
          prepend_args = function(_, ctx)
            local module = module_path(ctx)
            return module and { "-modpath", module } or {}
          end,
        },
      },
    },
  },
}
