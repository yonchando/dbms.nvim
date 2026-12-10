local config = require('dbms.config')

local M = {}

M.urls = {
    dadbod = 'https://github.com/tpope/vim-dadbod',
    ui = 'https://github.com/kristijanhusak/vim-dadbod-ui',
    completion = 'https://github.com/kristijanhusak/vim-dadbod-completion',
}

---@return string[]
function M.specs()
    local o = config.options
    local specs = {}
    for _, part in ipairs({ 'dadbod', 'ui', 'completion' }) do
        if o[part].enabled then
            table.insert(specs, M.urls[part])
        end
    end
    return specs
end

local function set_globals()
    local o = config.options
    if o.ui.enabled then
        for key, value in pairs(o.ui.config or {}) do
            vim.g['db_ui_' .. key] = value
        end
    end
    if o.dbs ~= nil then
        vim.g.dbs = o.dbs
    end
end

---@return "blink"|"cmp"|"omni"
function M.engine()
    local engine = config.options.completion.engine
    if engine ~= 'auto' then
        return engine
    end
    if pcall(require, 'blink.cmp') then
        return 'blink'
    end
    if pcall(require, 'cmp') then
        return 'cmp'
    end
    return 'omni'
end

local blink_provider_added = false

---@return boolean
local function setup_blink(filetypes)
    local ok, blink = pcall(require, 'blink.cmp')
    if not ok or type(blink.add_source_provider) ~= 'function' then
        return false
    end
    if not blink_provider_added then
        local cfg_ok, cfg = pcall(require, 'blink.cmp.config')
        local exists = cfg_ok
            and cfg.sources
            and cfg.sources.providers
            and cfg.sources.providers.dadbod
        if not exists then
            blink.add_source_provider('dadbod', {
                name = 'Dadbod',
                module = 'vim_dadbod_completion.blink',
            })
        end
        for _, ft in ipairs(filetypes) do
            blink.add_filetype_source(ft, 'dadbod')
        end
        blink_provider_added = true
    end
    return true
end

local function setup_completion()
    local filetypes = config.options.completion.filetypes
    local engine = M.engine()
    if engine == 'blink' and not setup_blink(filetypes) then
        engine = 'omni'
    end
    vim.api.nvim_create_autocmd('FileType', {
        group = vim.api.nvim_create_augroup('dbms_completion', { clear = true }),
        pattern = filetypes,
        callback = function(ev)
            if engine == 'cmp' then
                local ok, cmp = pcall(require, 'cmp')
                if ok then
                    cmp.setup.buffer({
                        sources = { { name = 'vim-dadbod-completion' }, { name = 'buffer' } },
                    })
                    return
                end
            end
            if engine ~= 'blink' then
                vim.bo[ev.buf].omnifunc = 'vim_dadbod_completion#omni'
            end
        end,
    })
end

-- A file each plugin puts on 'runtimepath', used to tell whether it is installed.
M.runtime_files = {
    dadbod = 'plugin/dadbod.vim',
    ui = 'plugin/db_ui.vim',
    completion = 'plugin/vim_dadbod_completion.vim',
}

--- lazy.nvim manages plugins itself: dbms.nvim must not install anything then.
---@return boolean
function M.is_lazy()
    return package.loaded['lazy'] ~= nil or package.loaded['lazy.core.config'] ~= nil
end

--- Enabled parts whose plugin is not on 'runtimepath'.
---@return string[] parts, e.g. { 'ui', 'completion' }
function M.missing()
    local missing = {}
    for _, part in ipairs({ 'dadbod', 'ui', 'completion' }) do
        if
            config.options[part].enabled
            and #vim.api.nvim_get_runtime_file(M.runtime_files[part], false) == 0
        then
            table.insert(missing, part)
        end
    end
    return missing
end

---@param part string
---@return string owner/repo
function M.repo(part)
    return (M.urls[part]:gsub('^https://github.com/', ''))
end

local function warn_missing_lazy()
    local missing = M.missing()
    if #missing == 0 then
        return
    end
    local repos = vim.tbl_map(function(part)
        return "'" .. M.repo(part) .. "'"
    end, missing)
    vim.notify(
        'dbms.nvim: lazy.nvim detected, so dadbod plugins are not installed automatically.\n'
            .. 'Missing: '
            .. table.concat(repos, ', ')
            .. '\nAdd them to the dependencies of dbms.nvim in your lazy spec.',
        vim.log.levels.WARN
    )
end

---@param add? fun(specs: string[], opts: table) override vim.pack.add (tests)
function M.setup(add)
    set_globals()
    local specs = M.specs()
    if #specs == 0 then
        return
    end
    if not add and M.is_lazy() then
        warn_missing_lazy()
        if config.options.completion.enabled then
            setup_completion()
        end
        return
    end
    add = add or (vim.pack and vim.pack.add)
    if add then
        add(specs, { confirm = false })
    else
        for _, url in ipairs(specs) do
            pcall(vim.cmd.packadd, url:match('[^/]+$'))
        end
    end
    if config.options.completion.enabled then
        setup_completion()
    end
end

return M
