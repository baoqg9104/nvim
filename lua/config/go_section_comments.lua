local declarations = require("config.go_declarations")
local node_text = vim.treesitter.get_node_text
local M = {}

local labels = {
  [declarations.groups.constructor] = "Constructors",
  [declarations.groups.exported_function] = "Exported functions",
  [declarations.groups.method] = "Methods",
  [declarations.groups.private_function] = "Unexported functions",
}

local handwritten = {
  ["// Constants"] = "Constants",
  ["// Errors"] = "Errors",
  ["// Variables"] = "Variables",
  ["// Interfaces"] = "Interfaces",
  ["// Entry point"] = "Entry point",
  ["// Initialization"] = "Initialization",
  ["// Unexported methods"] = "Unexported methods",
  ["// Private methods"] = "Unexported methods",
  ["// Private functions"] = "Unexported functions",
  ["// Types"] = "Types",
}
for _, label in pairs(labels) do
  handwritten["// " .. label] = label
end

local separator = "// " .. string.rep("-", 77)
local legacy_markers = {}
for heading in pairs(handwritten) do
  legacy_markers["// --- " .. heading:sub(4) .. " ---"] = true
end

local function blank(line)
  return line ~= nil and line:match("^%s*$") ~= nil
end

local function remove_markers(lines, root)
  local remove = {}
  local after_package = false
  for node in root:iter_children() do
    if node:type() == "package_clause" then
      after_package = true
    elseif after_package and node:type() == "comment" then
      local row, col = node:start()
      local last_row = node:end_()
      if row == last_row and col == 0 and blank(lines[row]) then
        local first = row + 1
        local line = lines[first]
        if line == separator and handwritten[lines[first + 1]] and blank(lines[first + 2]) then
          remove[first], remove[first + 1], remove[first + 2] = true, true, true
        elseif legacy_markers[line] and blank(lines[first + 1]) then
          remove[first], remove[first + 1] = true, true
        end
      end
    end
  end
  if not next(remove) then
    return lines
  end

  local result = {}
  for index, line in ipairs(lines) do
    if not remove[index] then
      result[#result + 1] = line
    end
  end
  return result
end

local function is_interface(node)
  if node:type() == "interface_type" then
    return true
  end
  if node:type() == "parenthesized_type" then
    for child in node:iter_children() do
      if child:named() and child:type() ~= "comment" then
        return is_interface(child)
      end
    end
  end
  return false
end

local function type_group(node)
  local interfaces, types = 0, 0
  for spec in node:iter_children() do
    if spec:type() == "type_spec" or spec:type() == "type_alias" then
      local definition = spec:field("type")[1]
      if not definition then
        return
      end
      if is_interface(definition) then
        interfaces = interfaces + 1
      else
        types = types + 1
      end
    end
  end
  if types == 0 and interfaces > 0 then
    return "Interfaces"
  end
  if interfaces == 0 and types > 0 then
    return "Types"
  end
end

local function specs(node, kind)
  local result = {}
  for child in node:iter_children() do
    if child:type() == kind then
      result[#result + 1] = child
    elseif child:type() == kind .. "_list" then
      for spec in child:iter_children() do
        if spec:type() == kind then
          result[#result + 1] = spec
        end
      end
    end
  end
  return result
end

local error_constructors = { errors = "New", fmt = "Errorf" }

local function add_error_imports(imports, node, source)
  for _, spec in ipairs(specs(node, "import_spec")) do
    local path = node_text(spec:field("path")[1], source):sub(2, -2)
    if error_constructors[path] then
      local alias = spec:field("name")[1]
      local name = alias and node_text(alias, source) or path
      imports[name] = error_constructors[path]
    end
  end
end

local function is_error_call(node, source, imports)
  local callee = node:type() == "call_expression" and node:field("function")[1]
  if callee and callee:type() == "selector_expression" then
    local package = node_text(callee:field("operand")[1], source)
    return imports[package] == node_text(callee:field("field")[1], source)
  end
  return false
end

local function is_error_spec(spec, source, imports)
  local names = spec:field("name")
  for _, name in ipairs(names) do
    local suffix = node_text(name, source):match("^[Ee]rr(.+)$")
    if not suffix or not declarations.is_exported(suffix) then
      return false
    end
  end

  local explicit_type = spec:field("type")[1]
  if explicit_type then
    return node_text(explicit_type, source) == "error"
  end

  local values = spec:field("value")[1]
  local count = 0
  if values then
    for value in values:iter_children() do
      if value:named() and value:type() ~= "comment" then
        if not is_error_call(value, source, imports) then
          return false
        end
        count = count + 1
      end
    end
  end
  return count > 0 and count == #names
end

local function label_for(node, source, is_main_package, imports)
  local kind = node:type()
  if kind == "type_declaration" then
    return type_group(node)
  end
  if kind == "const_declaration" and #specs(node, "const_spec") > 0 then
    return "Constants"
  end
  if kind == "var_declaration" then
    local variables = specs(node, "var_spec")
    local all_errors, has_named = true, false
    for _, spec in ipairs(variables) do
      all_errors = all_errors and is_error_spec(spec, source, imports)
      for _, name in ipairs(spec:field("name")) do
        has_named = has_named or node_text(name, source) ~= "_"
      end
    end
    if has_named then
      return all_errors and "Errors" or "Variables"
    end
    return
  end
  if kind == "function_declaration" and node:field("body")[1] then
    local name = node_text(node:field("name")[1], source)
    if name == "init" then
      return "Initialization"
    end
    if is_main_package and name == "main" then
      return "Entry point"
    end
  end
  local item = declarations.implementation(node, source, is_main_package)
  if item then
    if item.group == declarations.groups.method and not item.exported then
      return "Unexported methods"
    end
    return labels[item.group]
  end
end

local function manual_heading(lines, first, last)
  if first == last then
    local title = lines[first + 1]
    return title == "// Input types" and "Types" or handwritten[title]
  end
  if last == first + 1 and lines[first + 1] == separator and lines[last + 1] == "// Input types" then
    return "Types"
  end
end

local function headings(lines, root, source)
  local insert = {}
  local imports = {}
  local group, manual
  local leading, leading_end, leading_directive
  local previous_end = -1
  local seen_package, is_main_package = false, false
  local node = root:named_child(0)
  while node do
    local row, col = node:start()
    local end_row = node:end_()
    local next_node = node:next_named_sibling()
    if leading and row > leading_end + 1 then
      group, manual = nil, manual_heading(lines, leading, leading_end)
      leading, leading_end = nil, nil
    end

    if node:type() == "comment" then
      if row == previous_end then
        -- Inline and multiline trailing comments belong to the previous declaration.
        previous_end = end_row
      else
        leading, leading_end = leading or row, end_row
        leading_directive = leading_directive or declarations.is_directive(node, source)
      end
    else
      if node:type() == "package_clause" then
        seen_package, is_main_package = true, declarations.is_main_package(node, source)
      elseif node:type() == "import_declaration" then
        add_error_imports(imports, node, source)
      end

      local label
      if
        seen_package
        and not leading_directive
        and row ~= previous_end
        and (not next_node or next_node:start() ~= end_row or next_node:type() == "comment")
        and (leading or lines[row + 1]:sub(1, col):match("^%s*$"))
      then
        label = label_for(node, source, is_main_package, imports)
      end
      if label ~= group then
        group = label
        if label and label ~= manual then
          insert[(leading or row) + 1] = label
        end
      end
      manual = nil
      leading, leading_end, leading_directive = nil, nil, nil
      previous_end = end_row
    end
    node = next_node
  end
  return insert, seen_package
end

function M.add(lines)
  local source = table.concat(lines, "\n") .. "\n"
  local root = declarations.parse(source)
  if root:has_error() then
    return nil, "Fix the Go syntax errors before adding section comments."
  end
  if declarations.has_line_directive(root, source) then
    return nil, "This file uses Go line directives. Section comments were skipped."
  end

  local clean = remove_markers(lines, root)
  if clean ~= lines then
    source = table.concat(clean, "\n") .. "\n"
    root = declarations.parse(source)
  end
  local insert, seen_package = headings(clean, root, source)
  if not seen_package then
    return nil, "A Go package declaration is required to add section comments."
  end
  local result = {}
  for index, line in ipairs(clean) do
    if insert[index] then
      if not blank(result[#result]) then
        result[#result + 1] = ""
      end
      result[#result + 1] = separator
      result[#result + 1] = "// " .. insert[index]
      result[#result + 1] = ""
    end
    result[#result + 1] = line
  end
  if next(insert) and declarations.parse(table.concat(result, "\n") .. "\n"):has_error() then
    return nil, "Section comments could not be placed safely."
  end
  return result
end

function M.apply(buf)
  if vim.bo[buf].filetype ~= "go" or not vim.bo[buf].modifiable then
    vim.notify("GoSectionComments requires a modifiable Go buffer.", vim.log.levels.WARN)
    return
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local ok, result, err = pcall(M.add, lines)
  if not ok or not result then
    vim.notify(ok and err or result, vim.log.levels.WARN, { title = "Go section comments" })
  elseif not vim.deep_equal(result, lines) then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, result)
  end
end

return M
