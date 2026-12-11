local M = {}

---@class DbmsConfig
M.defaults = {
    -- tree-sitter-dbml parser for *.dbml files.
    treesitter = {
        enabled = true,
        -- Install the dbml parser with nvim-treesitter when it is missing.
        auto_install = true,
        highlight = true,
        indent = true,
        fold = true,
        url = 'https://github.com/yonchando/tree-sitter-dbml',
        branch = 'main',
    },
    -- Built-in DBML formatter (needs the dbml parser): gq, :DbmsFormat.
    format = {
        enabled = true,
        -- Format *.dbml buffers before writing them.
        on_save = false,
        -- Align column names and types inside tables.
        align = true,
        -- Indent unit: a number of spaces or a string such as '\t'.
        -- nil follows the buffer's 'shiftwidth' and 'expandtab'.
        indent = nil,
    },
    -- https://github.com/tpope/vim-dadbod
    -- ui and completion need dadbod: with dadbod.enabled = false both are ignored.
    dadbod = {
        enabled = true,
    },
    -- Database panel (:Dbms), built with https://github.com/MunifTanjim/nui.nvim
    ui = {
        enabled = true,
        position = 'right',
        width = 40,
        -- Saved sources: a JSON list of { name, url }.
        sources_file = vim.fn.stdpath('data') .. '/dbms/sources.json',
        -- Drivers offered by A; url is the prefix put in the url prompt.
        drivers = {
            { name = 'mysql', url = 'mysql://' },
            { name = 'pgsql', url = 'postgresql://' },
            { name = 'oracle', url = 'oracle://' },
            { name = 'sqlite', url = 'sqlite:' },
            { name = 'redis', url = 'redis://' },
        },
        -- <CR> on a table or view: SELECT * ... LIMIT query_limit
        query_limit = 100,
        console = {
            -- Consoles are files: <dir>/<source>/<console>.sql
            dir = vim.fn.stdpath('data') .. '/dbms/console',
            -- Visual mode only: run the selected queries.
            run = '<CR>',
            -- Where dadbod's result opens: 'bottom' | 'top' | 'right' | 'left' | 'tab'
            result = 'bottom',
        },
        diagram = {
            -- Diagrams are files: <dir>/<name>.dbml
            dir = vim.fn.stdpath('data') .. '/dbms/diagram',
        },
    },
    -- https://github.com/kristijanhusak/vim-dadbod-completion
    completion = {
        enabled = true,
        filetypes = { 'sql', 'mysql', 'plsql' },
        -- "auto" (blink.cmp, then nvim-cmp, then omnifunc) | "blink" | "cmp" | "omni"
        engine = 'auto',
        -- Built-in completion in *.dbml buffers: keywords, types, settings and the
        -- file's tables, columns and enums. Works without dadbod.
        dbml = {
            enabled = true,
            -- Extra column types to offer.
            types = {},
        },
    },
}

M.options = vim.deepcopy(M.defaults)

---@param opts? DbmsConfig
function M.setup(opts)
    M.options = vim.tbl_deep_extend('force', vim.deepcopy(M.defaults), opts or {})
    -- The panel and dadbod-completion need vim-dadbod: without it, ignore both.
    if not M.options.dadbod.enabled then
        M.options.ui.enabled = false
        M.options.completion.enabled = false
    end
    return M.options
end

return M
