local M = {}

M.groups = { constructor = 1, exported_function = 2, method = 3, private_function = 4 }

function M.parse(source)
  local trees = vim.treesitter.get_string_parser(source, "go"):parse()
  assert(trees and trees[1], "Go parser returned no syntax tree")
  return trees[1]:root()
end

function M.has_line_directive(root, source)
  if not (source:find("//line ", 1, true) or source:find("/*line ", 1, true)) then
    return false
  end
  local query = vim.treesitter.query.parse("go", "(comment) @comment")
  for _, comment in query:iter_captures(root, source) do
    local body = vim.treesitter.get_node_text(comment, source)
    if body:match("^//line ") or body:match("^/%*line ") then
      return true
    end
  end
  return false
end

function M.is_directive(node, source)
  local body = vim.treesitter.get_node_text(node, source)
  return body:match("^//[%w_]+:[%w_%-]") or body:match("^//export%s") or body:match("^//extern%s")
end

local function base_type(node)
  if not node then
    return
  end
  local kind = node:type()
  if kind == "type_identifier" then
    return node
  elseif kind == "generic_type" then
    return node:field("type")[1]
  elseif kind == "pointer_type" or kind == "parenthesized_type" then
    for child in node:iter_children() do
      if child:named() and child:type() ~= "comment" then
        return base_type(child)
      end
    end
  end
end

local function receiver_type(node)
  local receiver = node:field("receiver")[1]
  for parameter in receiver:iter_children() do
    if parameter:type() == "parameter_declaration" then
      return base_type(parameter:field("type")[1])
    end
  end
end

-- Go uses Unicode Lu. Vim's uppercase class includes titlecase and omits uppercase
-- letters without case mappings, so adjust it using the Unicode 15.0 ranges used by Go.
local titlecase =
  vim.regex([=[\C^[\u01C5\u01C8\u01CB\u01F2\u1F88-\u1F8F\u1F98-\u1F9F\u1FA8-\u1FAF\u1FBC\u1FCC\u1FFC]]=])
local uppercase = vim.regex(
  [[\C^[[:upper:]\u03D2-\u03D4\u2102\u2107\u210B-\u210D\u2110-\u2112\u2115\u2119-\u211D\u2124\u2128]]
    .. [[\u212C-\u212D\u2130-\u2131\u2133\u213E-\u213F\u2145\U0001D400-\U0001D419\U0001D434-\U0001D44D]]
    .. [[\U0001D468-\U0001D481\U0001D49C\U0001D49E-\U0001D49F\U0001D4A2\U0001D4A5-\U0001D4A6]]
    .. [[\U0001D4A9-\U0001D4AC\U0001D4AE-\U0001D4B5\U0001D4D0-\U0001D4E9\U0001D504-\U0001D505]]
    .. [[\U0001D507-\U0001D50A\U0001D50D-\U0001D514\U0001D516-\U0001D51C\U0001D538-\U0001D539]]
    .. [[\U0001D53B-\U0001D53E\U0001D540-\U0001D544\U0001D546\U0001D54A-\U0001D550\U0001D56C-\U0001D585]]
    .. [[\U0001D5A0-\U0001D5B9\U0001D5D4-\U0001D5ED\U0001D608-\U0001D621\U0001D63C-\U0001D655]]
    .. [[\U0001D670-\U0001D689\U0001D6A8-\U0001D6C0\U0001D6E2-\U0001D6FA\U0001D71C-\U0001D734]]
    .. [=[\U0001D756-\U0001D76E\U0001D790-\U0001D7A8\U0001D7CA]]=]
)

function M.is_exported(name)
  return uppercase:match_str(name) ~= nil and titlecase:match_str(name) == nil
end

function M.implementation(node, source, is_main_package)
  local kind = node:type()
  if (kind ~= "function_declaration" and kind ~= "method_declaration") or not node:field("body")[1] then
    return
  end
  local name = vim.treesitter.get_node_text(node:field("name")[1], source)
  local exported = M.is_exported(name)
  if kind == "function_declaration" then
    if name == "init" or (is_main_package and name == "main") then
      return
    end
    local constructor = name == "New" or (name:match("^[Nn]ew") and M.is_exported(name:sub(4)))
    if constructor then
      return { group = M.groups.constructor, exported = exported, name = name }
    end
    return {
      group = exported and M.groups.exported_function or M.groups.private_function,
      exported = exported,
      name = name,
    }
  end
  local receiver = receiver_type(node)
  if receiver then
    return {
      group = M.groups.method,
      exported = exported,
      name = name,
      receiver = vim.treesitter.get_node_text(receiver, source),
    }
  end
end

function M.is_main_package(node, source)
  local identifier = node:named_child(node:named_child_count() - 1)
  return vim.treesitter.get_node_text(identifier, source) == "main"
end

return M
