local M = {}

local function normalize(lines)
  -- Conform omits the final newline, which Go's grammar requires.
  local source = table.concat(lines, "\n") .. "\n"
  local parser = vim.treesitter.get_string_parser(source, "go")
  local trees = parser:parse()
  local tree = trees and trees[1]
  if not tree then
    return lines
  end
  if tree:root():has_error() then
    return lines
  end

  local comments = {}
  local query = vim.treesitter.query.parse("go", "(comment) @comment")
  for _, node in query:iter_captures(tree:root(), source) do
    local first, _, last = node:range()
    for row = first + 1, last + 1 do
      comments[row] = true
    end
  end

  local remove = {}
  for node in tree:root():iter_children() do
    if node:type() == "import_declaration" then
      local first, _, last = node:range()
      for row = first + 1, last + 1 do
        if not comments[row] and lines[row]:match("^%s*$") then
          remove[row] = true
        end
      end
    end
  end

  local result = {}
  for row, line in ipairs(lines) do
    if not remove[row] then
      result[#result + 1] = line
    end
  end
  return result
end

function M.normalize(lines)
  -- Parser and query failures must leave the original input untouched.
  local ok, result = pcall(normalize, lines)
  return ok and result or lines
end

return M
