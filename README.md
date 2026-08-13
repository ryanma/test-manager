# test-manager

A stack-based test list manager for Rails. Maintains a list of test files and line references, supports push/pop for context switching, and generates `rails test` commands. Each Git worktree uses its own test list by default. Includes a Neovim plugin for adding tests directly from your editor.

## Installation

### CLI

Add `bin/tm` to your `$PATH`:

```sh
ln -s /path/to/test-manager/bin/tm ~/.local/bin/tm
```

### Neovim Plugin

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "ryanma/test-manager",
  config = function()
    require("test-manager").setup()
  end,
}
```

## CLI Usage

```
tm <command> [args]
```

| Command | Description |
|---|---|
| `add <entry>...` | Append entries to the active test list |
| `set <entry>...` | Replace active list with given entries |
| `push` | Push active list to stack, start blank |
| `pop` | Pop previous list from stack |
| `reset [--all]` | Clear active list (`--all` clears stack too) |
| `list [--all]` | Print active entries (`--all` shows full file) |
| `cmd` | Print the rails test command |
| `wcmd` | Print the watchexec command |
| `run` | Execute the rails test command |
| `watch` | Execute watchexec with the test command |
| `edit` | Open test list in `$EDITOR` |

## Neovim Plugin

### Setup

```lua
require("test-manager").setup({
  tm_path = "tm",           -- path to the tm binary (default: "tm", found on $PATH)
  prefix = "<Leader>c",     -- key prefix for default mappings
  mappings = true,          -- set to false to skip default keymaps
})
```

### Default Keymappings

All mappings use the configured prefix (default `<Leader>c`).

| Mapping | Mode | Description |
|---|---|---|
| `{prefix}f` | n | Add test file |
| `{prefix}l` | n | Add test line |
| `{prefix}l` | v | Add test name pattern (from selection) |
| `{prefix}c` | n | Add test context (treesitter) |
| `{prefix}F` | n | Set test file |
| `{prefix}L` | n | Set test line |
| `{prefix}L` | v | Set test name pattern (from selection) |
| `{prefix}C` | n | Set test context (treesitter) |
| `{prefix}p` | n | Push test list to stack |
| `{prefix}o` | n | Pop test list from stack |
| `{prefix}r` | n | Reset test list |
| `{prefix}s` | n | Show test list |
| `{prefix}t` | n | Test list to location list |
| `{prefix}e` | n | Test errors to location list |

### Custom Keymappings

Disable the defaults and map the functions yourself:

```lua
require("test-manager").setup({ mappings = false })

local tm = require("test-manager")
vim.keymap.set("n", "<Leader>tf", tm.add_file)
vim.keymap.set("n", "<Leader>tl", tm.add_line)
vim.keymap.set("v", "<Leader>tl", tm.add_name_pattern)
vim.keymap.set("n", "<Leader>tc", tm.add_context)
vim.keymap.set("n", "<Leader>tF", tm.set_file)
vim.keymap.set("n", "<Leader>tL", tm.set_line)
vim.keymap.set("v", "<Leader>tL", tm.set_name_pattern)
vim.keymap.set("n", "<Leader>tC", tm.set_context)
vim.keymap.set("n", "<Leader>tp", tm.push)
vim.keymap.set("n", "<Leader>to", tm.pop)
vim.keymap.set("n", "<Leader>tr", tm.reset)
vim.keymap.set("n", "<Leader>ts", tm.show_list)
vim.keymap.set("n", "<Leader>tt", tm.test_list_to_loclist)
vim.keymap.set("n", "<Leader>te", tm.test_errors_to_loclist)
```

### Functions

All functions are available on the module returned by `require("test-manager")`:

| Function | Description |
|---|---|
| `add_file()` | Add the current file to the test list |
| `add_line()` | Add the current file:line to the test list |
| `add_name_pattern()` | Add a name pattern from the visual selection |
| `add_context()` | Add the enclosing context block (via treesitter) |
| `set_file()` | Replace the test list with the current file |
| `set_line()` | Replace the test list with the current file:line |
| `set_name_pattern()` | Replace the test list with a name pattern from selection |
| `set_context()` | Replace the test list with the enclosing context block |
| `push()` | Push the current list onto the stack |
| `pop()` | Pop the previous list from the stack |
| `reset()` | Clear the active test list |
| `show_list()` | Show the current test list |
| `test_list_to_loclist()` | Populate the location list from the test list |
| `test_errors_to_loclist()` | Populate the location list from test output errors |

## Configuration

### Environment Variables

| Variable | Default | Description |
|---|---|---|
| `TM_TESTLIST` | `<worktree>/tmp/testlist` | Explicit test list path override |
| `TM_TESTOUTPUT` | `/tmp/testoutput` | Path to the test output file |
| `PI_WELCOMEHOME_TEST_LOCK_FILE` | `tmp/test-manager.lock` | Lockfile path, relative to the current directory |

Without `TM_TESTLIST`, `tm` finds the Git worktree containing its current working directory, creates the worktree's `tmp/` directory when needed, and uses `<worktree>/tmp/testlist`. This keeps lists separate across linked worktrees and resolves nested working directories to the same list. It falls back to `/tmp/testlist` when run outside Git or when worktree-local storage cannot be prepared.

Before executing a generated test command, `tm` checks the path in `PI_WELCOMEHOME_TEST_LOCK_FILE`, relative to its current directory. Tests are skipped while that file exists. When the variable is unset, `tm` checks `tmp/test-manager.lock`.

The Neovim plugin inherits Neovim's current working directory when it invokes `tm`; list and lockfile selection are not based independently on the current buffer. Test output remains global unless `TM_TESTOUTPUT` is set.

## Dependencies

- [watchexec](https://github.com/watchexec/watchexec) for `tm watch`
- `unbuffer` (from the `expect` package) for `tm run`
- Neovim with [treesitter](https://github.com/nvim-treesitter/nvim-treesitter) for context detection in Ruby test files

## License

[MIT](LICENSE)
