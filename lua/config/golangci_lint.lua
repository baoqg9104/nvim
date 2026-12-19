local M = {}
local uv = vim.uv

local config_names = { ".golangci.yml", ".golangci.yaml", ".golangci.toml", ".golangci.json" }
local makefile_names = { "GNUmakefile", "makefile", "Makefile" }

function M.executable()
  local mason = vim.fn.stdpath("data") .. "/mason/bin/golangci-lint"
  return vim.fn.executable(mason) == 1 and mason or vim.fn.exepath("golangci-lint")
end

function M.project(directory)
  if not directory or directory == "" then
    return
  end
  directory = vim.fs.normalize(vim.fs.abspath(directory))
  directory = uv.fs_realpath(directory) or directory
  local mod = vim.fs.find("go.mod", { path = directory, upward = true, type = "file" })[1]
  local git = vim.fs.find(".git", { path = directory, upward = true })[1]
  local root = git and vim.fs.dirname(git) or mod and vim.fs.dirname(mod) or directory
  local config = vim.fs.find(config_names, {
    path = directory,
    upward = true,
    type = "file",
    stop = vim.fs.dirname(root),
  })[1]
  return config, mod
end

local function write_new_file(path, contents)
  local file, open_error = uv.fs_open(path, "wx", 438) -- 0666, filtered by umask
  if not file then
    return nil, open_error
  end

  local written, write_error = uv.fs_write(file, contents, 0)
  local closed, close_error = uv.fs_close(file)
  if written ~= #contents or not closed then
    local removed, remove_error = uv.fs_unlink(path)
    local message = write_error or close_error or "Incomplete write."
    if not removed then
      message = message .. "\nCould not remove the partial file. " .. remove_error
    end
    return nil, message
  end
  return true
end

local function loaded_buffer(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_name(buf) == path then
    return buf
  end
end

local function ensure_makefile(root, config)
  for _, name in ipairs(makefile_names) do
    local candidate = vim.fs.joinpath(root, name)
    local buf = loaded_buffer(candidate)
    if uv.fs_lstat(candidate) or (buf and vim.bo[buf].modified) then
      vim.notify("Keeping the existing " .. name .. " in " .. root)
      return
    end
  end

  local template = vim.api.nvim_get_runtime_file("scripts/golangci-Makefile", false)[1]
  if not template then
    vim.notify("Could not find the GolangCI-Lint Makefile template.", vim.log.levels.ERROR)
    return
  end

  -- Project configuration can be in the module, a nested package, or a shared parent.
  local base, prefix = root, ""
  local relative = vim.fs.relpath(base, config)
  while not relative do
    base = vim.fs.dirname(base)
    prefix = prefix .. "../"
    relative = vim.fs.relpath(base, config)
  end
  local config_arg = vim.fn.shellescape(prefix .. relative):gsub("%$", "$$")
  local contents = table.concat(vim.fn.readfile(template), "\n") .. "\n"
  contents = contents:gsub("__GOLANGCI_CONFIG__", function()
    return config_arg
  end)
  local makefile = vim.fs.joinpath(root, "Makefile")
  local written, err = write_new_file(makefile, contents)
  if written then
    vim.notify("Created " .. makefile .. ". Run make lint or make fmt-check from the module root.")
  else
    vim.notify("Could not create " .. makefile .. ". " .. err, vim.log.levels.ERROR)
  end
end

function M.open_config()
  local name = vim.api.nvim_buf_get_name(0)
  local directory = name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()
  local config, mod = M.project(directory)
  if not config and not mod then
    vim.notify("Open a file in a Go module before creating a GolangCI-Lint config.", vim.log.levels.WARN)
    return
  end

  local create = config == nil
  config = config or vim.fs.joinpath(vim.fs.dirname(mod), ".golangci.yml")
  local target = loaded_buffer(config)
  local modified = target and vim.bo[target].modified
  if create and mod and not modified then
    local module_path
    for _, line in ipairs(vim.fn.readfile(mod)) do
      local module = line:match("^%s*module%s+([^%s]+)")
      if module then
        module_path = module:gsub('^"', ""):gsub('"$', "")
        break
      end
    end
    if not module_path then
      vim.notify("The project's go.mod has no module path.", vim.log.levels.ERROR)
      return
    end
    local template = vim.api.nvim_get_runtime_file("scripts/golangci-template.yml", false)[1]
    if not template then
      vim.notify("Could not find the GolangCI-Lint starter template.", vim.log.levels.ERROR)
      return
    end
    local replacements = {
      ['"__GO_MODULE_SECTION__"'] = vim.json.encode("prefix(" .. module_path .. "/)"),
      ['"__GO_MODULE_PATH__"'] = vim.json.encode(module_path),
      ['"__GO_MODULE_PREFIX__"'] = vim.json.encode(module_path .. "/"),
    }
    local starter = vim.tbl_map(function(line)
      return (line:gsub('"__GO_MODULE_%u+__"', replacements))
    end, vim.fn.readfile(template))
    local written, err = write_new_file(config, table.concat(starter, "\n") .. "\n")
    if not written then
      vim.notify("Could not create " .. config .. ". " .. err, vim.log.levels.ERROR)
      return
    end
  end

  if target and name ~= config then
    vim.api.nvim_set_current_buf(target)
  end
  if (create and not modified) or (not target and name ~= config) then
    vim.api.nvim_cmd({ cmd = "edit", args = { config }, magic = { file = false, bar = false } }, {})
  end
  if create and modified then
    vim.notify("The config has unsaved edits. Save it with :w to use it.", vim.log.levels.INFO)
  elseif mod then
    ensure_makefile(vim.fs.dirname(mod), config)
  end
  local binary = M.executable()
  vim.notify(
    "Validate the saved config with "
      .. vim.fn.shellescape(binary ~= "" and binary or "golangci-lint")
      .. " config verify --config "
      .. vim.fn.shellescape(config)
  )
end

return M
