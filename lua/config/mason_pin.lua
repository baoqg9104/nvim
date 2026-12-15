local M = {}

local function lock_path()
  return vim.fs.joinpath(vim.fn.stdpath("config"), "tools-lock.json")
end

local function read_lock(path)
  local lock = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  if type(lock) ~= "table" or type(lock.packages) ~= "table" then
    error("Expected a packages object in " .. path, 0)
  end
  return lock
end

function M.complete(prefix)
  local ok, lock = pcall(read_lock, lock_path())
  if not ok then
    return {}
  end
  return vim.fn.sort(vim.tbl_filter(function(name)
    return vim.startswith(name, prefix)
  end, vim.tbl_keys(lock.packages)))
end

local function write_lock(path, lock)
  local uv = vim.uv
  local data = vim.json.encode(lock, { indent = "  ", sort_keys = true }) .. "\n"
  local mode = bit.band(assert(uv.fs_stat(path)).mode, 511)
  local fd, temporary = uv.fs_mkstemp(path .. ".XXXXXX")
  if not fd then
    error(temporary, 0)
  end

  local bytes, write_error = uv.fs_write(fd, data, 0)
  local closed, close_error = uv.fs_close(fd)
  local ok, err = pcall(function()
    assert(bytes == #data, write_error or "Incomplete lockfile write")
    assert(closed, close_error)
    assert(uv.fs_chmod(temporary, mode))
    assert(uv.fs_rename(temporary, path))
  end)
  if not ok then
    uv.fs_unlink(temporary)
    error(err, 0)
  end
end

local function pin(names)
  local path = assert(vim.uv.fs_realpath(lock_path()))
  for _, buffer in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buffer].modified and vim.uv.fs_realpath(vim.api.nvim_buf_get_name(buffer)) == path then
      error("Save or discard unsaved edits to tools-lock.json first.", 0)
    end
  end

  local lock = read_lock(path)
  local registry = require("mason-registry")
  local selected = #names > 0
  local changes, skipped = {}, {}
  for _, name in ipairs(selected and names or vim.fn.sort(vim.tbl_keys(lock.packages))) do
    local previous = lock.packages[name]
    if type(previous) ~= "string" then
      error(name .. " has no version pin in tools-lock.json.", 0)
    end

    local version
    if registry.is_installed(name) then
      version = registry.get_package(name):get_installed_version()
    end
    if not version then
      if selected then
        error("Mason has no installed version for " .. name .. ".", 0)
      end
      skipped[#skipped + 1] = name
    elseif version ~= previous then
      lock.packages[name] = version
      changes[#changes + 1] = ("%s %s → %s"):format(name, previous, version)
    end
  end

  local message = "Selected pins already match Mason."
  if #changes > 0 then
    write_lock(path, lock)
    message = "Updated tools-lock.json\n" .. table.concat(changes, "\n")
  end
  if #skipped > 0 then
    message = message .. "\nSkipped without an installed version: " .. table.concat(skipped, ", ")
  end
  return message
end

function M.pin(names)
  local ok, message = pcall(pin, names)
  vim.notify(message, ok and vim.log.levels.INFO or vim.log.levels.ERROR, { title = "MasonPin" })
end

return M
