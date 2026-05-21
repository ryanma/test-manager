local tm_path = "/home/ryan/workspace/test-manager/bin/tm"

local function tm(...)
  local args = { ... }
  local cmd = tm_path
  for _, arg in ipairs(args) do
    cmd = cmd .. " " .. vim.fn.shellescape(arg)
  end
  return vim.fn.system(cmd)
end

local function rel_path()
  return vim.fn.expand("%:~:.")
end

local function file_line()
  return rel_path() .. ":" .. vim.fn.line(".")
end

local function get_visual_selection()
  local _, line_start, col_start = unpack(vim.fn.getpos("'<"))
  local _, line_end, col_end = unpack(vim.fn.getpos("'>"))
  local lines = vim.fn.getline(line_start, line_end)
  if #lines == 0 then
    return ""
  end
  lines[#lines] = string.sub(lines[#lines], 1, col_end)
  lines[1] = string.sub(lines[1], col_start)
  return table.concat(lines, "\n")
end

local function file_name_pattern()
  local selection = get_visual_selection()
  return rel_path() .. ' --name "$(printf \'%q\' "/' .. selection .. '/")"'
end

local function find_enclosing_context_name()
  local bufnr = vim.api.nvim_get_current_buf()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1

  local ok, parser = pcall(vim.treesitter.get_parser, bufnr, "ruby")
  if not ok or not parser then
    return nil
  end

  local tree = parser:parse()[1]
  if not tree then
    return nil
  end

  local root = tree:root()
  local node = root:named_descendant_for_range(row, 0, row, 0)

  while node do
    if node:type() == "call" then
      local method_node = node:field("method")[1]
      if method_node then
        local method_name = vim.treesitter.get_node_text(method_node, bufnr)
        if method_name == "context" then
          local args_node = node:field("arguments")[1]
          if args_node then
            local first_arg = args_node:named_child(0)
            if first_arg then
              local text = vim.treesitter.get_node_text(first_arg, bufnr)
              local content = text:match('^"(.*)"$') or text:match("^'(.*)'$")
              if content then
                return content
              end
            end
          end
        end
      end
    end
    node = node:parent()
  end

  return nil
end

local function file_context_name()
  local context_name = find_enclosing_context_name()
  if context_name then
    return rel_path() .. ' --name "$(printf \'%q\' "/' .. context_name .. '/")"'
  else
    return file_line()
  end
end

local function copy_and_notify(entry, action)
  vim.fn.setreg("+", entry)
  vim.notify(action .. ": " .. entry, vim.log.levels.INFO)
end

local function set_test_location_list()
  local lines = vim.fn.systemlist("grep ']:$\\|bin/rails' " .. vim.fn.shellescape("/tmp/testoutput"))
  vim.fn.setloclist(0, {}, " ", {
    lines = lines,
    efm = "%m [%f:%l]:,bin/rails test %f:%l",
  })
  vim.cmd("lfirst")
end

local function set_testlist_location_list()
  local output = tm("list")
  if not output or output == "" then
    vim.notify("Test list is empty", vim.log.levels.WARN)
    return
  end
  local items = {}
  for line in output:gmatch("[^\n]+") do
    local file, lnum = line:match("^(.+):(%d+)$")
    if file and lnum then
      table.insert(items, { filename = file, lnum = tonumber(lnum), text = line })
    else
      table.insert(items, { filename = line, lnum = 1, text = line })
    end
  end
  vim.fn.setloclist(0, items)
  vim.cmd("lfirst")
end

local function show_list()
  local output = tm("list")
  if output and output ~= "" then
    vim.notify(output, vim.log.levels.INFO)
  else
    vim.notify("Test list is empty", vim.log.levels.WARN)
  end
end

-- Add mappings (append to active section) — lowercase

vim.keymap.set("n", "<Leader>cf", function()
  local entry = rel_path()
  tm("add", entry)
  copy_and_notify(entry, "add")
end, { desc = "Add test file" })

vim.keymap.set("n", "<Leader>cl", function()
  local entry = file_line()
  tm("add", entry)
  copy_and_notify(entry, "add")
end, { desc = "Add test line" })

vim.keymap.set("v", "<Leader>cl", function()
  local entry = file_name_pattern()
  vim.fn.system(tm_path .. " add " .. entry)
  copy_and_notify(entry, "add")
end, { desc = "Add test name pattern" })

vim.keymap.set("n", "<Leader>cc", function()
  local entry = file_context_name()
  vim.fn.system(tm_path .. " add " .. entry)
  copy_and_notify(entry, "add")
end, { desc = "Add test context" })

-- Set mappings (overwrite active section) — uppercase

vim.keymap.set("n", "<Leader>cF", function()
  local entry = rel_path()
  tm("set", entry)
  copy_and_notify(entry, "set")
end, { desc = "Set test file" })

vim.keymap.set("n", "<Leader>cL", function()
  local entry = file_line()
  tm("set", entry)
  copy_and_notify(entry, "set")
end, { desc = "Set test line" })

vim.keymap.set("v", "<Leader>cL", function()
  local entry = file_name_pattern()
  vim.fn.system(tm_path .. " set " .. entry)
  copy_and_notify(entry, "set")
end, { desc = "Set test name pattern" })

vim.keymap.set("n", "<Leader>cC", function()
  local entry = file_context_name()
  vim.fn.system(tm_path .. " set " .. entry)
  copy_and_notify(entry, "set")
end, { desc = "Set test context" })

-- Stack operations

vim.keymap.set("n", "<Leader>cp", function()
  tm("push")
  vim.notify("Pushed test list to stack", vim.log.levels.INFO)
end, { desc = "Push test list" })

vim.keymap.set("n", "<Leader>co", function()
  tm("pop")
  vim.notify("Popped test list from stack", vim.log.levels.INFO)
end, { desc = "Pop test list" })

vim.keymap.set("n", "<Leader>cr", function()
  tm("reset")
  vim.notify("Reset test list", vim.log.levels.INFO)
end, { desc = "Reset test list" })

-- Show, location lists, errors

vim.keymap.set("n", "<Leader>cs", show_list, { desc = "Show test list" })
vim.keymap.set("n", "<Leader>ct", set_testlist_location_list, { desc = "Test list to location list" })
vim.keymap.set("n", "<Leader>ce", set_test_location_list, { desc = "Test errors to location list" })
