local M = {}

local config = {
  tm_path = "tm",
  prefix = "<Leader>c",
  mappings = true,
}

local function tm(...)
  local args = { ... }
  local cmd = config.tm_path
  for _, arg in ipairs(args) do
    cmd = cmd .. " " .. vim.fn.shellescape(arg)
  end
  return vim.fn.system(cmd)
end

local function tm_raw(subcmd, entry)
  return vim.fn.system(config.tm_path .. " " .. subcmd .. " " .. entry)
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

local function get_testoutput_path()
  return vim.env.TM_TESTOUTPUT or "/tmp/testoutput"
end

function M.add_file()
  local entry = rel_path()
  tm("add", entry)
  copy_and_notify(entry, "add")
end

function M.add_line()
  local entry = file_line()
  tm("add", entry)
  copy_and_notify(entry, "add")
end

function M.add_name_pattern()
  local entry = file_name_pattern()
  tm_raw("add", entry)
  copy_and_notify(entry, "add")
end

function M.add_context()
  local entry = file_context_name()
  tm_raw("add", entry)
  copy_and_notify(entry, "add")
end

function M.set_file()
  local entry = rel_path()
  tm("set", entry)
  copy_and_notify(entry, "set")
end

function M.set_line()
  local entry = file_line()
  tm("set", entry)
  copy_and_notify(entry, "set")
end

function M.set_name_pattern()
  local entry = file_name_pattern()
  tm_raw("set", entry)
  copy_and_notify(entry, "set")
end

function M.set_context()
  local entry = file_context_name()
  tm_raw("set", entry)
  copy_and_notify(entry, "set")
end

function M.push()
  tm("push")
  vim.notify("Pushed test list to stack", vim.log.levels.INFO)
end

function M.pop()
  tm("pop")
  vim.notify("Popped test list from stack", vim.log.levels.INFO)
end

function M.reset()
  tm("reset")
  vim.notify("Reset test list", vim.log.levels.INFO)
end

function M.show_list()
  local output = tm("list")
  if output and output ~= "" then
    vim.notify(output, vim.log.levels.INFO)
  else
    vim.notify("Test list is empty", vim.log.levels.WARN)
  end
end

function M.test_list_to_loclist()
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

function M.test_errors_to_loclist()
  local testoutput = get_testoutput_path()
  local lines = vim.fn.systemlist("grep ']:$\\|bin/rails' " .. vim.fn.shellescape(testoutput))
  vim.fn.setloclist(0, {}, " ", {
    lines = lines,
    efm = "%m [%f:%l]:,bin/rails test %f:%l",
  })
  vim.cmd("lfirst")
end

local function setup_keymaps()
  local p = config.prefix

  vim.keymap.set("n", p .. "f", M.add_file, { desc = "TM: Add test file" })
  vim.keymap.set("n", p .. "l", M.add_line, { desc = "TM: Add test line" })
  vim.keymap.set("v", p .. "l", M.add_name_pattern, { desc = "TM: Add test name pattern" })
  vim.keymap.set("n", p .. "c", M.add_context, { desc = "TM: Add test context" })

  vim.keymap.set("n", p .. "F", M.set_file, { desc = "TM: Set test file" })
  vim.keymap.set("n", p .. "L", M.set_line, { desc = "TM: Set test line" })
  vim.keymap.set("v", p .. "L", M.set_name_pattern, { desc = "TM: Set test name pattern" })
  vim.keymap.set("n", p .. "C", M.set_context, { desc = "TM: Set test context" })

  vim.keymap.set("n", p .. "p", M.push, { desc = "TM: Push test list" })
  vim.keymap.set("n", p .. "o", M.pop, { desc = "TM: Pop test list" })
  vim.keymap.set("n", p .. "r", M.reset, { desc = "TM: Reset test list" })

  vim.keymap.set("n", p .. "s", M.show_list, { desc = "TM: Show test list" })
  vim.keymap.set("n", p .. "t", M.test_list_to_loclist, { desc = "TM: Tests to loclist" })
  vim.keymap.set("n", p .. "e", M.test_errors_to_loclist, { desc = "TM: Errors to loclist" })
end

function M.setup(opts)
  config = vim.tbl_deep_extend("force", config, opts or {})
  if config.mappings then
    setup_keymaps()
  end
end

return M
