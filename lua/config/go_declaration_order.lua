local M = {}

local groups = {
  { "Create", "Add", "Insert" },
  { "Get", "Find", "Fetch", "Load", "Read" },
  { "List", "Search" },
  { "Update", "Set" },
  { "Delete", "Remove" },
}

local function rank(name)
  for index, prefixes in ipairs(groups) do
    for _, prefix in ipairs(prefixes) do
      local next_char = name:sub(#prefix + 1, #prefix + 1)
      if name:sub(1, #prefix) == prefix and (next_char == "" or next_char:match("[A-Z]")) then
        return index
      end
    end
  end
  return #groups + 1
end

function M.less(a, b)
  local ar, br = rank(a.name), rank(b.name)
  if ar ~= br then
    return ar < br
  end
  if a.name ~= b.name then
    return a.name < b.name
  end
  return a.first < b.first
end

return M
