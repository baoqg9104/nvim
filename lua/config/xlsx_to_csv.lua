local M = {}
local uv = vim.uv

local function notify_error(message)
  vim.notify(message, vim.log.levels.ERROR, { title = "XlsxToCsv" })
end

local function write_csv(path, contents)
  local file, open_error = uv.fs_open(path, "wx", 438) -- 0666, filtered by umask
  if not file then
    return nil, open_error
  end

  local written, write_error = uv.fs_write(file, contents, 0)
  local closed, close_error = uv.fs_close(file)
  if written ~= #contents or not closed then
    local removed, remove_error = uv.fs_unlink(path)
    local message = write_error or close_error or "Incomplete CSV write"
    if not removed then
      message = message .. "\nCould not remove the partial CSV. " .. remove_error
    end
    return nil, message
  end
  return true
end

function M.convert(workbook, sheet)
  workbook = vim.fn.fnamemodify(workbook, ":p")
  local info = uv.fs_stat(workbook)
  if workbook:sub(-5):lower() ~= ".xlsx" or not info or info.type ~= "file" then
    notify_error("Expected an existing .xlsx file. " .. workbook)
    return
  end

  local output = workbook:sub(1, -6) .. ".csv"
  if uv.fs_lstat(output) then
    notify_error("CSV already exists. " .. output)
    return
  end

  local config = vim.fn.stdpath("config")
  local python = config .. "/.venv/xlsx2csv/bin/python"
  if vim.fn.executable(python) ~= 1 then
    notify_error("Set up the converter by running bash " .. vim.fn.shellescape(config .. "/scripts/setup-xlsx2csv.sh"))
    return
  end

  local command = { python, "-I", "-m", "xlsx2csv" }
  if sheet then
    command[#command + 1] = "--sheetname=" .. sheet
  end
  command[#command + 1] = workbook

  local started, spawn_error = pcall(
    vim.system,
    command,
    {},
    vim.schedule_wrap(function(result)
      if result.code ~= 0 then
        local stderr = vim.trim(result.stderr or "")
        notify_error(stderr ~= "" and stderr or "Converter exited with code " .. result.code)
        return
      end

      local ok, write_error = write_csv(output, result.stdout or "")
      if not ok then
        notify_error("Could not create " .. output .. "\n" .. write_error)
        return
      end

      local opened, open_error = pcall(
        vim.api.nvim_cmd,
        { cmd = "split", args = { output }, magic = { file = false, bar = false } },
        {}
      )
      if not opened then
        notify_error("Saved " .. output .. " but could not open it. " .. open_error)
        return
      end
      vim.cmd.CsvViewEnable()
    end)
  )
  if not started then
    notify_error(tostring(spawn_error))
  end
end

return M
