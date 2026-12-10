# dbms.nvim

Database tooling for Neovim in one `setup()`:

- [tree-sitter-dbml](https://github.com/yonchando/tree-sitter-dbml): `dbml` filetype,
  highlighting, indentation and folding for `*.dbml` files.
- [vim-dadbod](https://github.com/tpope/vim-dadbod): run queries with `:DB`.
- [vim-dadbod-ui](https://github.com/kristijanhusak/vim-dadbod-ui): `:DBUI` drawer.
- [vim-dadbod-completion](https://github.com/kristijanhusak/vim-dadbod-completion): table and
  column completion in SQL buffers (blink.cmp, nvim-cmp or omnifunc).

With vim.pack, the dadbod plugins you enable are installed by `setup()`. With lazy.nvim you
install them yourself (see [lazy.nvim](#lazynvim)).

## Requirements

- Neovim 0.12+ (for `vim.pack`) with nvim-treesitter `main`
  (0.11 with nvim-treesitter `master` also works for the parser).
- `tree-sitter` CLI 0.26.1+ and a C compiler to build the parser.

## Install

### vim.pack

The dadbod plugins you enable are installed automatically by `setup()`.

```lua
vim.pack.add({
    'https://github.com/nvim-treesitter/nvim-treesitter',
    'https://github.com/yonchando/dbms.nvim',
})

require('dbms').setup()
```

### lazy.nvim

With lazy.nvim, dbms.nvim installs nothing: add the dadbod plugins you enable to
`dependencies` yourself. `setup()` only configures them, and warns about any enabled plugin
that is missing.

```lua
{
    'yonchando/dbms.nvim',
    dependencies = {
        'nvim-treesitter/nvim-treesitter',
        'tpope/vim-dadbod',
        'kristijanhusak/vim-dadbod-ui',
        'kristijanhusak/vim-dadbod-completion',
    },
    opts = {}, -- calls require('dbms').setup(opts)
}
```

The parser is installed on the first `setup()`; reinstall with `:DbmsInstallParser`
or `:TSInstall dbml`.

## Configuration

Defaults:

```lua
require('dbms').setup({
    treesitter = {
        enabled = true,
        auto_install = true, -- install the dbml parser when missing
        highlight = true,
        indent = true,
        fold = true,
        url = 'https://github.com/yonchando/tree-sitter-dbml',
        branch = 'main',
    },
    -- ui and completion need dadbod: with dadbod.enabled = false both are ignored.
    dadbod = { enabled = true },
    ui = {
        enabled = true,
        -- vim.g['db_ui_' .. key] = value for every key, e.g. winwidth -> g:db_ui_winwidth
        config = {
            use_nerd_fonts = 1,
            win_position = 'left',
            winwidth = 40,
        },
    },
    completion = {
        enabled = true,
        filetypes = { 'sql', 'mysql', 'plsql' },
        engine = 'auto', -- 'auto' | 'blink' | 'cmp' | 'omni'
    },
    dbs = nil, -- written to vim.g.dbs, e.g. { dev = 'postgres://localhost/dev' }
})
```

`ui` and `completion` need `dadbod`: with `dadbod.enabled = false` both are ignored.

## Commands

| Command              | Description                                   |
| -------------------- | --------------------------------------------- |
| `:DbmsInstallParser` | Install the tree-sitter-dbml parser           |
| `:checkhealth dbms`  | Check the parser, build tools and dadbod setup |

dadbod's own commands (`:DB`, `:DBUI`, `:DBUIToggle`, ...) are available after `setup()`.

## Tests

```sh
tests/run.sh
```
