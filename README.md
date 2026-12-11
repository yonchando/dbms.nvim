# dbms.nvim

Database tooling for Neovim in one `setup()`:

- [tree-sitter-dbml](https://github.com/yonchando/tree-sitter-dbml): `dbml` filetype,
  highlighting, indentation and folding for `*.dbml` files, plus a built-in
  [formatter](#formatting) and [completion](#dbml-completion).
- **Database panel** (`:Dbms`): a right-side panel built with
  [nui.nvim](https://github.com/MunifTanjim/nui.nvim) to save database sources, browse their
  schemas, tables, columns, keys and indexes, and write queries in SQL consoles.
- [vim-dadbod](https://github.com/tpope/vim-dadbod): runs the queries (`:DB`).
- [vim-dadbod-completion](https://github.com/kristijanhusak/vim-dadbod-completion): table and
  column completion in SQL buffers (blink.cmp, nvim-cmp or omnifunc).

With vim.pack, the plugins you enable are installed by `setup()`. With lazy.nvim you
install them yourself (see [lazy.nvim](#lazynvim)).

## Requirements

- Neovim 0.12+ (for `vim.pack`) with nvim-treesitter `main`
  (0.11 with nvim-treesitter `master` also works for the parser).
- `tree-sitter` CLI 0.26.1+ and a C compiler to build the parser.
- The client of each database you browse: `psql`, `mysql` or `sqlite3`.

## Install

### vim.pack

vim-dadbod, nui.nvim and vim-dadbod-completion are installed automatically by `setup()`.

```lua
vim.pack.add({
    'https://github.com/nvim-treesitter/nvim-treesitter',
    'https://github.com/yonchando/dbms.nvim',
})

require('dbms').setup()
```

### lazy.nvim

With lazy.nvim, dbms.nvim installs nothing: add the plugins you enable to `dependencies`
yourself. `setup()` only configures them, and warns about any enabled plugin that is missing.

```lua
{
    'yonchando/dbms.nvim',
    dependencies = {
        'nvim-treesitter/nvim-treesitter',
        'tpope/vim-dadbod',
        'MunifTanjim/nui.nvim',
        'kristijanhusak/vim-dadbod-completion',
    },
    opts = {}, -- calls require('dbms').setup(opts)
}
```

The parser is installed on the first `setup()`; reinstall with `:DbmsInstallParser`
or `:TSInstall dbml`.

## Database panel

`:Dbms` toggles the panel. Line 1 shows `Help <?>`. Line 3 is the `Database` node, which
holds your sources (expanded by default):

```
 Database               Help <?>

▾ Database
  ▾ app  postgresql
    ▾ public
      ▾ Tables (2)
        ▾ users
          ▸ Columns (4)
          ▸ Keys (1)
          ▸ Indexes (2)
        ▸ orders
      ▸ Views (1)
      ▸ Sequences (1)
  ▸ shop  mysql
```

| Driver | Tree |
| --- | --- |
| pgsql | source → schemas → Tables / Views / Sequences → table → Columns / Keys / Indexes |
| mysql | source → Tables / Views → table → Columns / Keys / Indexes |
| sqlite | source → Tables / Views → table → Columns / Keys / Indexes |
| oracle, redis | can be added, and their consoles work; browsing is not supported yet |

A source browses the database named in its url (`postgresql://user@host/app`,
`mysql://user@host/shop`, `sqlite:/path/to/app.db`). Type the user name and password as they
are: special characters such as `@ : / # ? %` are percent-encoded when the source is saved
(`user:p@ss@localhost` becomes `user:p%40ss@localhost`).

| Key | Action |
| --- | --- |
| `<Tab>` | Expand / collapse |
| `<CR>` | On a table or view: open `SELECT * … LIMIT 100` and run it; on a console or diagram file: open it; elsewhere: expand / collapse |
| `o` | Open the source's most recent console |
| `n` | New console for the source, or a new `.dbml` file in the Diagrams section (asks for a name) |
| `A` | Add a source: pick a driver, then enter the url (prefilled with `mysql://`, `postgresql://`, …) and a name |
| `r` | Rename the source, or the console / diagram file under the cursor |
| `d` | Delete the source (asks; also offers to delete its consoles), or the console / diagram file under the cursor (asks) |
| `R` | Refresh the node under the cursor |
| `?` | Show the keymaps |
| `q` | Close the panel |

### Consoles

Consoles are SQL files stored per source in `ui.console.dir/<source>/<name>.sql`, so they
survive restarts. `o` opens the console you opened most recently (or creates `console.sql`),
and `n` creates a new named one. A console is bound to its source (`b:db`), so
dadbod-completion works in it. The panel's **Consoles** section, below Database, lists each
source's console files; `<CR>` on one opens it.

To run queries, select them in visual mode and press `<CR>` (`ui.console.run`). This runs
the selection with `:DB`, so one or several statements can be run at once. Normal-mode `<CR>`
is left alone.

Results open where `ui.console.result` says, never over the query:

| `result` | Result window |
| --- | --- |
| `'bottom'` (default) | full-width split at the bottom |
| `'top'` | full-width split at the top |
| `'right'` | split to the right of the query |
| `'left'` | split to the left of the query |
| `'tab'` | a new tab for every run |

Later runs reuse the open result window (bottom/top height: `'previewheight'`).

### Diagrams

The panel's **Diagrams** section, below Consoles, lists the `.dbml` files in
`ui.diagram.dir`. With the cursor in that section, `n` asks for a name and creates
`<name>.dbml`. `<CR>` opens a file, `r` renames it and `d` deletes it.

## Formatting

`.dbml` buffers have a built-in formatter, built on the tree-sitter-dbml parser:

- `gq{motion}` (for example `gggqG`) formats through `'formatexpr'`.
- `:DbmsFormat` formats the buffer. `:'<,'>DbmsFormat` formats only the definitions that the range touches.
- With `format.on_save = true`, buffers are formatted before they are written.

The formatter puts one item per line and normalizes spacing (`[pk, not null]`, `ref: > users.id`,
`varchar(255)`). It aligns column names and types inside a table, puts a blank line between blocks,
and keeps runs of one-line `Ref:` together. Strings, `'''notes'''`, `` `expressions` ``, quoted names
and comments keep their exact text. A buffer with a syntax error is left as it is.

The indent follows `'shiftwidth'` and `'expandtab'`, unless you set `format.indent`.

To use it from [conform.nvim](https://github.com/stevearc/conform.nvim):

```lua
require('conform').setup({
    formatters_by_ft = { dbml = { 'dbms' } },
    formatters = {
        dbms = {
            format = function(_, ctx, lines, callback)
                local f = require('dbms.format')
                local out, err = f.format_text(table.concat(lines, '\n'), f.buf_opts(ctx.buf))
                if not out then
                    return callback(err)
                end
                callback(nil, vim.split(out:gsub('\n$', ''), '\n', { plain = true }))
            end,
        },
    },
})
```

## DBML completion

`.dbml` buffers get completion from the file itself. It uses the same engine as SQL completion:
blink.cmp (v1 or v2), nvim-cmp or `'omnifunc'` (`<C-x><C-o>`). It does not need dadbod.

| Where | Suggestions |
| --- | --- |
| Start of a line | `Table`, `Ref`, `enum`, `TableGroup`, … as snippets; in a table: `indexes`, `checks`, `Note`, `records` |
| After a column name | Column types, the file's enums, and `completion.dbml.types` |
| Inside `[ … ]` | Settings for that spot: column (`pk`, `not null`, `default:`, `ref:`, …), index, ref, table or group |
| After `delete:` / `update:` / `type:` | `cascade`, `set null`, `no action`, … / `btree`, `hash` |
| `Ref:` lines, `Ref { }`, `[ref: > …]` | Tables and aliases; after `table.` the columns of that table (columns from `~partials` included) |
| `~` | TablePartial names |
| `indexes { }`, `records (…)` | Columns of the table |
| `TableGroup { }` | Tables |
| `enum.` in a records row | That enum's values |

Nothing is suggested inside strings or comments.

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
    format = {
        enabled = true, -- 'formatexpr' (gq) in dbml buffers
        on_save = false, -- format before writing
        align = true, -- align column names and types in tables
        indent = nil, -- nil: 'shiftwidth'/'expandtab'; or a number of spaces, or '\t'
    },
    -- ui and completion need dadbod: with dadbod.enabled = false both are ignored.
    dadbod = { enabled = true },
    -- Database panel (:Dbms)
    ui = {
        enabled = true,
        position = 'right',
        width = 40,
        sources_file = vim.fn.stdpath('data') .. '/dbms/sources.json',
        -- drivers offered by A; url is the prefix put in the url prompt
        drivers = {
            { name = 'mysql', url = 'mysql://' },
            { name = 'pgsql', url = 'postgresql://' },
            { name = 'oracle', url = 'oracle://' },
            { name = 'sqlite', url = 'sqlite:' },
            { name = 'redis', url = 'redis://' },
        },
        query_limit = 100, -- <CR> on a table or view
        console = {
            dir = vim.fn.stdpath('data') .. '/dbms/console', -- <dir>/<source>/<console>.sql
            run = '<CR>', -- visual mode only: run the selected queries
            -- where the result opens: 'bottom' | 'top' | 'right' | 'left' | 'tab'
            result = 'bottom',
        },
        diagram = {
            dir = vim.fn.stdpath('data') .. '/dbms/diagram', -- <dir>/<name>.dbml
        },
    },
    completion = {
        enabled = true,
        filetypes = { 'sql', 'mysql', 'plsql' },
        engine = 'auto', -- 'auto' | 'blink' | 'cmp' | 'omni'
        -- DBML completion in *.dbml buffers (works without dadbod)
        dbml = {
            enabled = true,
            types = {}, -- extra column types to offer
        },
    },
})
```

A `drivers` or `filetypes` list you pass replaces the default list instead of being merged
into it.

## Commands

| Command | Description |
| --- | --- |
| `:Dbms` | Toggle the database panel |
| `:DbmsInstallParser` | Install the tree-sitter-dbml parser |
| `:[range]DbmsFormat` | Format the DBML buffer, or the definitions in the range |
| `:checkhealth dbms` | Check the parser, dependencies and database clients |

## Tests

```sh
tests/run.sh
```
