local M = {}

local groups = {
  { "Create", "Add" },
  { "Get", "Find", "Fetch" },
  { "List", "Search" },
  { "Update", "Set" },
  { "Delete", "Remove" },
}

local function rank(name)
  for index, prefixes in ipairs(groups) do
    for _, prefix in ipairs(prefixes) do
      if name:sub(1, #prefix) == prefix then
        return index
      end
    end
  end
  return #groups + 1
end

function M.sort(lines)
  local source = table.concat(lines, "\n") .. "\n"
  local ok, parser = pcall(vim.treesitter.get_string_parser, source, "go")
  if not ok then
    return lines
  end
  local parsed, trees = pcall(parser.parse, parser)
  if not parsed or not trees[1] or trees[1]:root():has_error() then
    return lines
  end

  local function span(node)
    local first_row, _, first_byte = node:start()
    local last_row, _, last_byte = node:end_()
    return { first = first_byte, last = last_byte, first_row = first_row, last_row = last_row }
  end

  local function slice(first, last)
    return source:sub(first + 1, last)
  end

  local render
  render = function(node)
    local bounds = span(node)
    local edits = {}
    if node:type() == "interface_type" then
      local run, pending = {}, {}
      local function flush()
        local sorted = vim.list_extend({}, run)
        table.sort(sorted, function(a, b)
          local ar, br = rank(a.name), rank(b.name)
          if ar ~= br then
            return ar < br
          end
          if a.name ~= b.name then
            return a.name < b.name
          end
          return a.first < b.first
        end)
        for index, item in ipairs(run) do
          edits[#edits + 1] = { first = item.first, last = item.last, text = sorted[index].text }
        end
        run = {}
      end

      for child in node:iter_children() do
        if child:named() then
          local item = span(child)
          if child:type() == "comment" then
            local previous = run[#run]
            if #pending == 0 and previous and item.first_row == previous.last_row then
              previous.text = previous.text .. slice(previous.last, item.last)
              previous.last, previous.last_row = item.last, item.last_row
            else
              if #pending > 0 and item.first_row > pending[#pending].last_row + 1 then
                flush()
                pending = {}
              end
              pending[#pending + 1] = item
            end
          elseif child:type() == "method_elem" then
            if #pending > 0 then
              if item.first_row <= pending[#pending].last_row + 1 then
                item.first = pending[1].first
              else
                -- A comment separated from the method by a blank line is a section boundary.
                flush()
              end
            end
            pending = {}
            local name = child:field("name")[1]
            item.name = vim.treesitter.get_node_text(name, source)
            item.text = slice(item.first, span(child).first) .. render(child)
            run[#run + 1] = item
          else
            flush()
            pending = {}
            edits[#edits + 1] = { first = item.first, last = item.last, text = render(child) }
          end
        end
      end
      flush()
    else
      for child in node:iter_children() do
        if child:named() then
          local item = span(child)
          edits[#edits + 1] = { first = item.first, last = item.last, text = render(child) }
        end
      end
    end

    local result, cursor = {}, bounds.first
    for _, edit in ipairs(edits) do
      result[#result + 1] = slice(cursor, edit.first)
      result[#result + 1] = edit.text
      cursor = edit.last
    end
    result[#result + 1] = slice(cursor, bounds.last)
    return table.concat(result)
  end

  local result = render(trees[1]:root())
  -- Unusual inline comments can share a semicolon with a method. Never emit
  -- invalid syntax if moving such a comment would also move that separator.
  local valid, result_parser = pcall(vim.treesitter.get_string_parser, result, "go")
  if not valid then
    return lines
  end
  local checked, result_trees = pcall(result_parser.parse, result_parser)
  if not checked or not result_trees[1] or result_trees[1]:root():has_error() then
    return lines
  end
  return vim.split(result:sub(1, -2), "\n", { plain = true })
end

return M
