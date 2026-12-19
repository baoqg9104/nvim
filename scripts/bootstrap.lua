-- Installation only: no changes to the editor's normal startup configuration.
local function main()
  local phase = arg[1]
  local root = vim.fn.getcwd()
  local function read(path)
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end
  local lock = read(root .. "/lazy-lock.json")
  local lock_file = assert(io.open(root .. "/lazy-lock.json", "rb"))
  local lock_bytes = lock_file:read("*a")
  lock_file:close()
  local tools = read(root .. "/tools-lock.json")
  local plugins = vim.fn.stdpath("data") .. "/lazy/"
  local function command(args)
    local result = vim.system(args, { text = true }):wait(120000)
    assert(result.code == 0, table.concat(args, " ") .. ": " .. (result.stderr or ""))
    return vim.trim(result.stdout or "")
  end
  local function bootstrap(name, repo)
    local path = plugins .. name
    if not vim.uv.fs_stat(path) then
      command({ "git", "clone", "--filter=blob:none", "https://github.com/" .. repo .. ".git", path })
    end
    local current = command({ "git", "-C", path, "rev-parse", "HEAD" })
    if current ~= lock[name].commit then
      assert(command({ "git", "-C", path, "status", "--porcelain" }) == "", "Local plugin changes: " .. path)
      command({ "git", "-C", path, "fetch", "origin", lock[name].commit })
      command({ "git", "-C", path, "checkout", "--detach", lock[name].commit })
    end
    vim.opt.rtp:prepend(path)
  end
  if phase == "tools" then
    bootstrap("lazy.nvim", "folke/lazy.nvim")
    bootstrap("mason.nvim", "mason-org/mason.nvim")
    bootstrap("nvim-treesitter", "nvim-treesitter/nvim-treesitter")
    require("mason").setup({ registries = { tools.registry } })
    local registry = require("mason-registry")
    local refreshed, refresh_ok = false, false
    registry.refresh(function(ok)
      refreshed, refresh_ok = true, ok
    end)
    assert(
      vim.wait(180000, function()
        return refreshed
      end, 100),
      "Mason registry refresh timed out"
    )
    assert(refresh_ok, "Mason registry refresh failed")
    for _, name in ipairs(vim.tbl_keys(tools.packages)) do
      local version = tools.packages[name]
      local package = registry.get_package(name)
      if package:get_installed_version() ~= version then
        print("Installing " .. name .. "@" .. version)
        local done, installed = false, false
        package:install({ version = version }, function(ok)
          done, installed = true, ok
        end)
        assert(
          vim.wait(600000, function()
            return done
          end, 100),
          name .. " installation timed out"
        )
        assert(installed, name .. " installation failed; inspect :MasonLog")
      end
      assert(package:get_installed_version() == version, name .. " version mismatch")
    end
  elseif phase == "plugins" or phase == "verify" then
    bootstrap("lazy.nvim", "folke/lazy.nvim")
    bootstrap("nvim-treesitter", "nvim-treesitter/nvim-treesitter")
    -- Track parser tasks before LazyVim starts automatic installation/builds.
    local treesitter = require("nvim-treesitter")
    local parser_tasks = {}
    for _, method in ipairs({ "install", "update" }) do
      local original = treesitter[method]
      treesitter[method] = function(...)
        local task = original(...)
        parser_tasks[#parser_tasks + 1] = task
        return task
      end
    end
    vim.go.loadplugins = true -- -u NONE disables this; lazy.setup requires it.
    -- Preserve pins while Lazy discovers specs from not-yet-installed imports.
    local function preserve_lockfile() end
    require("lazy.manage.lock").update = preserve_lockfile
    -- Lazy's startup installer already uses lockfile=true for missing plugins.
    dofile(root .. "/init.lua")
    if phase == "plugins" then
      require("lazy").restore({ wait = true, show = false })
    end
    local config = require("lazy.core.config")
    for name, plugin in pairs(config.plugins) do
      assert(not require("lazy.core.plugin").has_errors(plugin), name .. " has installation errors; inspect :Lazy")
    end
    for _, notification in ipairs(config.spec.notifs) do
      assert(notification.level ~= vim.log.levels.ERROR, notification.msg)
    end
    for name, pin in pairs(lock) do
      assert(
        command({ "git", "-C", plugins .. name, "rev-parse", "HEAD" }) == pin.commit,
        name .. " differs from lockfile"
      )
    end
    assert(vim.deep_equal(read(root .. "/lazy-lock.json"), lock), "Plugin lockfile changed during restore")
    -- Lazy may reserialize an unchanged lockfile; preserve the committed bytes.
    local output = assert(io.open(root .. "/lazy-lock.json", "wb"))
    output:write(lock_bytes)
    output:close()
    require("lazy").load({
      plugins = {
        "nvim-treesitter",
        "conform.nvim",
        "nvim-dap",
        "csvview.nvim",
        "markdown-preview.nvim",
        "leetcode.nvim",
      },
    })
    require("telescope").load_extension("fzf")
    vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
    assert(vim.fn.maparg("<F5>", "n") ~= "", "Debug keymaps missing")
    assert(vim.fn.exists(":CsvViewToggle") == 2, "CSV commands missing")
    vim.bo.filetype = "markdown" -- Preview commands are buffer-local.
    assert(vim.fn.exists(":MarkdownPreviewToggle") == 2, "Markdown preview commands missing")
    assert(vim.fn.exists(":Leet") == 2, "LeetCode command missing")
    local parsers = LazyVim.opts("nvim-treesitter").ensure_installed
    local function missing_parsers()
      local installed = require("nvim-treesitter").get_installed("parsers")
      local missing = {}
      for _, parser in ipairs(parsers) do
        if not vim.tbl_contains(installed, parser) then
          missing[#missing + 1] = parser
        end
      end
      return missing
    end
    for _, task in ipairs(parser_tasks) do
      task:wait(600000)
    end
    if #missing_parsers() > 0 then
      -- Retry failed downloads/builds with less concurrency on smaller machines.
      require("nvim-treesitter").install(missing_parsers(), { max_jobs = 2, summary = true }):wait(600000)
    end
    local missing = missing_parsers()
    if #missing > 0 then
      require("nvim-treesitter.log").show()
      error("Missing parsers: " .. table.concat(missing, ", ") .. "; inspect :TSLog")
    end
    require("mason").setup({ registries = { tools.registry } })
    for name, version in pairs(tools.packages) do
      assert(
        require("mason-registry").get_package(name):get_installed_version() == version,
        name .. " version mismatch"
      )
    end
    assert(vim.g.colors_name == "tokyonight-moon", "Theme failed to load")
    -- fzf's Makefile produces libfzf.so on both platforms.
    assert(vim.uv.fs_stat(plugins .. "telescope-fzf-native.nvim/build/libfzf.so"), "Telescope native build missing")
    local os = vim.uv.os_uname().sysname == "Darwin" and "macos" or "linux"
    local suffix = os == "macos" and vim.uv.os_uname().machine == "arm64" and "-arm64" or ""
    assert(
      vim.fn.executable(plugins .. "markdown-preview.nvim/app/bin/markdown-preview-" .. os .. suffix) == 1,
      "Markdown preview helper missing"
    )
    if phase == "verify" then
      -- A fresh process sees parsers installed during the preceding phase.
      dofile(root .. "/tests/go_interface_sort.lua")
      dofile(root .. "/tests/go_implementation_sort.lua")
      dofile(root .. "/tests/go_section_comments.lua")
      dofile(root .. "/tests/go_format.lua")
      print("Restore verified: plugins, Mason tools, parsers, theme, builds, and Go formatting")
    end
  else
    error("Unknown bootstrap phase: " .. tostring(phase))
  end
end
local ok, err = xpcall(main, debug.traceback)
if not ok then
  io.stderr:write(vim.api.nvim_exec2("messages", { output = true }).output .. "\n")
  io.stderr:write(err .. "\n")
  vim.cmd("cquit 1")
end
vim.cmd("qa!")
