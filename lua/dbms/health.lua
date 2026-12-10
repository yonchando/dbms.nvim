local M = {}

function M.check()
    local h = vim.health
    local o = require('dbms.config').options

    h.start('dbms.nvim')
    if vim.fn.has('nvim-0.11') == 1 then
        h.ok('Neovim ' .. tostring(vim.version()))
    else
        h.error('Neovim 0.11+ is required')
    end

    h.start('tree-sitter-dbml')
    if pcall(require, 'nvim-treesitter') then
        h.ok('nvim-treesitter found')
    else
        h.warn('nvim-treesitter not found: the dbml parser cannot be installed')
    end
    if require('dbms.treesitter').has_parser() then
        h.ok('dbml parser installed')
    else
        h.warn('dbml parser not installed', { 'Run :DbmsInstallParser or :TSInstall dbml' })
    end
    for _, exe in ipairs({ 'tree-sitter', 'cc' }) do
        if vim.fn.executable(exe) == 1 then
            h.ok(exe .. ' found')
        else
            h.warn(exe .. ' not found (needed to build the parser)')
        end
    end

    h.start('dadbod')
    local dadbod = require('dbms.dadbod')
    local lazy = dadbod.is_lazy()
    if lazy then
        h.info('plugin manager: lazy.nvim (install the dadbod plugins yourself)')
    else
        h.info('plugin manager: vim.pack (dadbod plugins installed by setup())')
    end
    local checks = {
        { 'dadbod', 'vim-dadbod', vim.fn.exists(':DB') == 2 },
        { 'ui', 'nui.nvim', (pcall(require, 'nui.tree')) },
        {
            'completion',
            'vim-dadbod-completion',
            #vim.api.nvim_get_runtime_file('autoload/vim_dadbod_completion.vim', false) > 0,
        },
    }
    for _, c in ipairs(checks) do
        local part, name, found = c[1], c[2], c[3]
        if not o[part].enabled then
            h.info(name .. ' disabled')
        elseif found then
            h.ok(name .. ' loaded')
        elseif lazy then
            h.warn(name .. ' enabled but not installed', {
                "Add '"
                    .. dadbod.repo(part)
                    .. "' to the dependencies of dbms.nvim in your lazy spec",
            })
        else
            h.warn(name .. ' enabled but not loaded', { 'Call require("dbms").setup()' })
        end
    end
    if o.completion.enabled then
        h.info('completion engine: ' .. dadbod.engine())
    end

    h.start('database clients (for browsing in :Dbms)')
    for _, exe in ipairs({ 'psql', 'mysql', 'sqlite3' }) do
        if vim.fn.executable(exe) == 1 then
            h.ok(exe .. ' found')
        else
            h.info(exe .. ' not found')
        end
    end
end

return M
