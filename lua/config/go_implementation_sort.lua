local declarations = require("config.go_declarations")
local order = require("config.go_declaration_order")
local M = {}

local function less(a, b)
  if a.group ~= b.group then
    return a.group < b.group
  end
  if a.receiver_order ~= b.receiver_order then
    return a.receiver_order < b.receiver_order
  end
  if a.exported ~= b.exported then
    return a.exported
  end
  return order.less(a, b)
end

function M.sort(lines)
  local source = table.concat(lines, "\n") .. "\n"
  local root = declarations.parse(source)
  if root:has_error() or declarations.has_line_directive(root, source) then
    return lines
  end

  local function slice(first, last)
    return source:sub(first + 1, last)
  end
  local has_generate = source:find("\n//go:generate[ \t]") ~= nil

  local run, output = {}, {}
  local receivers, receiver_count = {}, 0
  local cursor = 0
  local function flush()
    if #run > 1 then
      local sorted = vim.list_extend({}, run)
      table.sort(sorted, less)
      for index, item in ipairs(run) do
        local replacement = sorted[index]
        output[#output + 1] = slice(cursor, item.first)
        output[#output + 1] = slice(replacement.first, replacement.last)
        cursor = item.last
      end
    end
    run, receivers, receiver_count = {}, {}, 0
  end

  local leading, leading_end, leading_directive
  local is_main_package = false
  local node = root:named_child(0)
  while node do
    local next_node = node:next_named_sibling()
    local first_row = node:start()
    if leading and first_row > leading_end + 1 then
      -- A detached comment divides sections.
      flush()
      leading, leading_end = nil, nil
      -- Compiler directives can apply to the next declaration across blank lines.
    end

    if node:type() == "comment" then
      leading = leading or node
      leading_end = node:end_()
      leading_directive = leading_directive or declarations.is_directive(node, source)
    else
      local last = node
      local directive = leading_directive
      local shared_separator = false
      while next_node and next_node:type() == "comment" and next_node:start() == last:end_() do
        local _, end_col = last:end_()
        local row, col = next_node:start()
        shared_separator = shared_separator or not lines[row + 1]:sub(end_col + 1, col):match("^%s*$")
        last = next_node
        directive = directive or declarations.is_directive(last, source)
        next_node = last:next_named_sibling()
      end

      local item
      if not directive and not shared_separator and leading_end ~= first_row then
        item = declarations.implementation(node, source, is_main_package)
      end
      if node:type() == "package_clause" then
        is_main_package = declarations.is_main_package(node, source)
      end

      local start_row, start_col, first = (leading or node):start()
      local end_row, end_col, last_byte = last:end_()
      local end_line = lines[end_row + 1]
      -- Shared lines and explicit semicolons cannot be moved as whole blocks.
      if not lines[start_row + 1]:sub(1, start_col):match("^%s*$") or not end_line:sub(end_col + 1):match("^%s*$") then
        item = nil
      end
      -- go generate reads matching lines even inside a function or raw string.
      if item and has_generate and slice(first, last_byte):find("\n//go:generate[ \t]") then
        item = nil
      end
      if item then
        if item.receiver and not receivers[item.receiver] then
          receiver_count = receiver_count + 1
          receivers[item.receiver] = receiver_count
        end
        item.receiver_order = receivers[item.receiver] or 0
        item.first = first - start_col
        item.last = last_byte + #end_line - end_col
        run[#run + 1] = item
      else
        flush()
      end
      leading, leading_end, leading_directive = nil, nil, nil
    end
    node = next_node
  end
  flush()

  output[#output + 1] = source:sub(cursor + 1)
  local result = table.concat(output)
  if result == source or declarations.parse(result):has_error() then
    return lines
  end
  return vim.split(result:sub(1, -2), "\n", { plain = true })
end

return M
