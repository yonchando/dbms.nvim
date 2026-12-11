local config = require('dbms.config')

local M = {}

M.lang = 'dbml'

--- Parser entry for nvim-treesitter (main branch).
local function parser_spec()
    local ts = config.options.treesitter
    return {
        install_info = {
            url = ts.url,
            branch = ts.branch,
            queries = 'queries',
        },
        tier = 2,
    }
end

--- Add the dbml entry to nvim-treesitter's parser table (main or master branch).
local function add_parser()
    local ok, parsers = pcall(require, 'nvim-treesitter.parsers')
    if not ok or type(parsers) ~= 'table' then
        return
    end
    if type(parsers.get_parser_configs) == 'function' then
        -- nvim-treesitter master (Neovim 0.11)
        local ts = config.options.treesitter
        parsers.get_parser_configs()[M.lang] = {
            install_info = { url = ts.url, files = { 'src/parser.c' }, branch = ts.branch },
            filetype = M.lang,
        }
    else
        parsers[M.lang] = parser_spec()
    end
end

local registered = false

--- Make :TSInstall dbml work. Safe to call more than once.
function M.register()
    if not registered then
        registered = true
        vim.api.nvim_create_autocmd('User', {
            group = vim.api.nvim_create_augroup('dbms_ts_register', { clear = true }),
            pattern = 'TSUpdate',
            callback = add_parser,
        })
    end
    add_parser()
end

---@return boolean
function M.has_parser()
    return (pcall(vim.treesitter.language.add, M.lang))
end

function M.install()
    M.register()
    local ok, nts = pcall(require, 'nvim-treesitter')
    if not ok then
        vim.notify(
            'dbms.nvim: nvim-treesitter is required to install the dbml parser',
            vim.log.levels.WARN
        )
        return
    end
    if type(nts.install) == 'function' then
        nts.install({ M.lang })
    else
        vim.cmd('TSInstall ' .. M.lang)
    end
end

---@param buf integer
local function attach(buf)
    local ts = config.options.treesitter
    if not M.has_parser() then
        return
    end
    if ts.highlight then
        pcall(vim.treesitter.start, buf, M.lang)
    end
    if ts.fold then
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            vim.wo[win][0].foldmethod = 'expr'
            vim.wo[win][0].foldexpr = 'v:lua.vim.treesitter.foldexpr()'
        end
    end
    if ts.indent and pcall(require, 'nvim-treesitter') then
        vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end

    local fmt = config.options.format
    if fmt.enabled then
        vim.bo[buf].formatexpr = "v:lua.require'dbms.format'.formatexpr()"
        local group = vim.api.nvim_create_augroup('dbms_format', { clear = false })
        vim.api.nvim_clear_autocmds({ group = group, buffer = buf })
        if fmt.on_save then
            vim.api.nvim_create_autocmd('BufWritePre', {
                group = group,
                buffer = buf,
                callback = function()
                    require('dbms.format').format_buf(buf)
                end,
            })
        end
    end
end

function M.setup()
    M.register()
    if config.options.treesitter.auto_install and not M.has_parser() then
        M.install()
    end
    vim.api.nvim_create_autocmd('FileType', {
        group = vim.api.nvim_create_augroup('dbms_ts', { clear = true }),
        pattern = M.lang,
        callback = function(ev)
            attach(ev.buf)
        end,
    })
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == M.lang then
            attach(buf)
        end
    end
end

return M
