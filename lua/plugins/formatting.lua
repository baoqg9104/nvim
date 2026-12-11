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

local gofumpt = {
  cwd = function(_, ctx)
    return ctx.dirname
  end,
  prepend_args = function(_, ctx)
    local module = module_path(ctx)
    return module and { "-modpath", module } or {}
  end,
}

local function gofumpt_extra(rule)
  return vim.tbl_extend("force", gofumpt, {
    inherit = "gofumpt",
    prepend_args = function(self, ctx)
      local args = gofumpt.prepend_args(self, ctx)
      args[#args + 1] = "-extra=" .. rule
      return args
    end,
  })
end

return {
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        go = { "go_pipeline", lsp_format = "never", timeout_ms = 3000 },
      },
      formatters = {
        go_pipeline = {
          format = function(self, ctx, lines, callback)
            require("config.go_format").format(self, ctx, lines, callback)
          end,
          timeout_ms = 3000,
        },
        sort_go_interface_methods = {
          format = function(_, _, lines, callback)
            callback(nil, require("config.go_interface_sort").sort(lines))
          end,
        },
        sort_go_implementations = {
          format = function(_, _, lines, callback)
            callback(nil, require("config.go_implementation_sort").sort(lines))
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
            return module and { "-local", module .. "/" } or {}
          end,
        },
        gofumpt = gofumpt,
        gofumpt_group_params = gofumpt_extra("group_params"),
        gofumpt_balance_calls = gofumpt_extra("balance_calls"),
        gofumpt_explicit_returns = gofumpt_extra("clothe_returns"),
      },
    },
  },
}
