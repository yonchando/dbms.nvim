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
    -- https://github.com/tpope/vim-dadbod
    -- ui and completion need dadbod: with dadbod.enabled = false both are ignored.
    dadbod = {
        enabled = true,
    },
    -- https://github.com/kristijanhusak/vim-dadbod-ui
    ui = {
        enabled = true,
        -- vim.g['db_ui_' .. key] = value for every key, e.g. winwidth -> g:db_ui_winwidth
        config = {
            use_nerd_fonts = 1,
            win_position = 'left',
            winwidth = 40,
        },
    },
    -- https://github.com/kristijanhusak/vim-dadbod-completion
    completion = {
        enabled = true,
        filetypes = { 'sql', 'mysql', 'plsql' },
        -- "auto" (blink.cmp, then nvim-cmp, then omnifunc) | "blink" | "cmp" | "omni"
        engine = 'auto',
    },
    -- Optional dadbod-ui connections, written to vim.g.dbs.
    -- e.g. { dev = 'postgres://localhost/dev' } or { { name = 'dev', url = '...' } }
    dbs = nil,
}

M.options = vim.deepcopy(M.defaults)

---@param opts? DbmsConfig
function M.setup(opts)
    M.options = vim.tbl_deep_extend('force', vim.deepcopy(M.defaults), opts or {})
    -- dadbod-ui and dadbod-completion need vim-dadbod: without it, ignore both.
    if not M.options.dadbod.enabled then
        M.options.ui.enabled = false
        M.options.completion.enabled = false
    end
    return M.options
end

return M
