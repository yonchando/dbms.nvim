---SQL consoles and table queries, run through vim-dadbod (:DB).
---
---Consoles are files: <ui.console.dir>/<source>/<console>.sql. Any buffer read from
---there gets `b:db` (the source's url), filetype sql and the visual-mode run keymap.

local M = {}

local function opts()
    return require('dbms.config').options.ui
end

---@param name string
---@return string
function M.sanitize(name)
    return (vim.trim(name):gsub('[/\\]', '_'))
end

---@return string
function M.root()
    return vim.fs.normalize(vim.fn.expand(opts().console.dir))
end

---@param source string source name
---@return string
function M.dir(source)
    return M.root() .. '/' .. M.sanitize(source)
end

---Consoles of a source, newest first (by mtime).
---@param source string
---@return string[] paths
function M.list(source)
    local items = {}
    for name, kind in vim.fs.dir(M.dir(source)) do
        if kind == 'file' and name:match('%.sql$') then
            local path = M.dir(source) .. '/' .. name
            local stat = vim.uv.fs_stat(path)
            local mtime = stat and (stat.mtime.sec + stat.mtime.nsec / 1e9) or 0
            table.insert(items, { path = path, mtime = mtime })
        end
    end
    table.sort(items, function(a, b)
        if a.mtime == b.mtime then
            return a.path < b.path
        end
        return a.mtime > b.mtime
    end)
    return vim.tbl_map(function(i)
        return i.path
    end, items)
end

---Buffer-local run keymap: visual mode only, runs the selected lines with :DB.
---@param buf integer
function M.set_keymaps(buf)
    local key = opts().console.run
    if key then
        vim.keymap.set('x', key, ':DB<CR>', {
            buffer = buf,
            silent = true,
            desc = 'dbms: run selected queries',
        })
    end
end

---@param buf integer
---@param url string
local function bind(buf, url)
    vim.b[buf].db = url
    if vim.bo[buf].filetype ~= 'sql' then
        vim.bo[buf].filetype = 'sql'
    end
    M.set_keymaps(buf)
end

---Window to open a file in: the previous window if it is a normal one, else any
---normal window that is not the panel, else a new split left of the panel.
---@param exclude? integer window to skip (default: the panel window)
---@return integer winid
function M.target_window(exclude)
    local panel_win = exclude or require('dbms.ui.panel').winid()
    local function usable(win)
        return win
            and win ~= 0
            and vim.api.nvim_win_is_valid(win)
            and win ~= panel_win
            and vim.api.nvim_win_get_config(win).relative == ''
    end
    local prev = vim.fn.win_getid(vim.fn.winnr('#'))
    if usable(prev) then
        return prev
    end
    local cur = vim.api.nvim_get_current_win()
    if usable(cur) then
        return cur
    end
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if usable(win) then
            return win
        end
    end
    vim.cmd('topleft vnew')
    return vim.api.nvim_get_current_win()
end

---@param source dbms.Source
---@param path string
function M.open_file(source, path)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    if vim.fn.filereadable(path) == 0 then
        vim.fn.writefile({}, path)
    end
    -- Opening counts as "recent".
    local now = os.time()
    pcall(vim.uv.fs_utime, path, now, now)
    vim.api.nvim_set_current_win(M.target_window())
    vim.cmd.edit(vim.fn.fnameescape(path))
    bind(vim.api.nvim_get_current_buf(), source.url)
end

---Open the source's most recent console (creates console.sql when there is none).
---@param source dbms.Source
function M.open_recent(source)
    local recent = M.list(source.name)[1]
    M.open_file(source, recent or (M.dir(source.name) .. '/console.sql'))
end

---Create (or open, if it exists) the console `name` of the source.
---@param source dbms.Source
---@param name string|nil
function M.open_named(source, name)
    name = M.sanitize(name or ''):gsub('%.sql$', '')
    if name == '' then
        return
    end
    M.open_file(source, M.dir(source.name) .. '/' .. name .. '.sql')
end

---@param source dbms.Source
function M.new(source)
    vim.ui.input({ prompt = 'Console name: ' }, function(name)
        if name then
            M.open_named(source, name)
        end
    end)
end

---Open a scratch buffer with SELECT * FROM <object> LIMIT n and run it.
---@param source dbms.Source
---@param schema string|nil
---@param object string
function M.query(source, schema, object)
    local driver = require('dbms.drivers').get(source.url)
    if not driver then
        return
    end
    if vim.fn.exists(':DB') ~= 2 then
        vim.notify('dbms.nvim: vim-dadbod is not loaded (:DB)', vim.log.levels.WARN)
        return
    end
    local sql = driver.select(schema, object, opts().query_limit)
    local name = 'dbms://'
        .. source.name
        .. '/'
        .. (schema and (schema .. '.') or '')
        .. object
        .. '.sql'
    local buf = vim.fn.bufnr('^' .. vim.fn.escape(name, '\\^$.*~[]') .. '$')
    if buf == -1 then
        buf = vim.api.nvim_create_buf(true, true)
        vim.api.nvim_buf_set_name(buf, name)
        vim.bo[buf].buftype = 'nofile'
        vim.bo[buf].bufhidden = 'hide'
        vim.bo[buf].swapfile = false
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { sql })
    vim.api.nvim_set_current_win(M.target_window())
    vim.api.nvim_win_set_buf(0, buf)
    bind(buf, source.url)
    vim.cmd('%DB')
end

---Rename a source's console folder (if it has one and the new name is free).
---@param old string
---@param new string
function M.rename_dir(old, new)
    local from, to = M.dir(old), M.dir(new)
    if vim.fn.isdirectory(from) == 1 and vim.fn.isdirectory(to) == 0 then
        vim.uv.fs_rename(from, to)
    end
end

---Bind console files to their source when they are read.
function M.setup()
    local group = vim.api.nvim_create_augroup('dbms_console', { clear = true })
    vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufNewFile' }, {
        group = group,
        pattern = '*.sql',
        callback = function(ev)
            local path = vim.fs.normalize(vim.api.nvim_buf_get_name(ev.buf))
            local root = M.root() .. '/'
            if not vim.startswith(path, root) then
                return
            end
            local folder = path:sub(#root + 1):match('^([^/]+)/[^/]+%.sql$')
            if not folder then
                return
            end
            for _, src in ipairs(require('dbms.sources').list()) do
                if M.sanitize(src.name) == folder then
                    bind(ev.buf, src.url)
                    return
                end
            end
        end,
    })
end

return M
